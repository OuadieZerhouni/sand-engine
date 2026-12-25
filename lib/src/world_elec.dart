part of 'world.dart';

/// S5: electricity.
///
/// Conductors keep their electric state in `life`:
///   bits 0..2 = phase (4 = head, 3..1 = refractory tail, 0 = idle)
///   bits 3..  = glow counter (lamps light while it is > 0)
/// A head energises idle conductive 8-neighbours (which are flagged as moved
/// so they only spread next step: 1 cell/step, symmetric in both
/// directions), heats itself by `sparkHeat`, and heats flammable neighbours.
extension _Elec on World {
  static const int _head = 4;
  static const int _glowMax = 24;

  void _energize(int i) {
    final l = life[i];
    if ((l & 7) == 0) life[i] = (l & ~7) | _head;
  }

  void _elecStep(int x, int y, int i, int e) {
    final l = life[i];
    final s = l & 7;
    var g = l >> 3;
    if (s == _head) {
      _spreadSpark(x, y, i);
      final sh = World._t.sparkHeat[e];
      if (sh > 0 && (stages & Stage.heat) != 0) {
        temp[i] = World._clampT(temp[i] + sh);
      }
      g = _glowMax;
    }
    final ns = s > 0 ? s - 1 : 0;
    if (g > 0) g--;
    life[i] = ns | (g << 3);
  }

  /// Energise conductive 8-neighbours; heat flammable ones.
  void _spreadSpark(int x, int y, int i) {
    final t = World._t;
    final w = width, h = height;
    final heat = (stages & Stage.heat) != 0;
    for (var dy = -1; dy <= 1; dy++) {
      final ny = y + dy;
      if (ny < 0 || ny >= h) continue;
      for (var dx = -1; dx <= 1; dx++) {
        if (dx == 0 && dy == 0) continue;
        final nx = x + dx;
        if (nx < 0 || nx >= w) continue;
        final j = ny * w + nx;
        final eb = el[j];
        if (t.conductive[eb] != 0) {
          final l = life[j];
          if ((l & 7) == 0) {
            life[j] = (l & ~7) | _head;
            flags[j] |= World._kMoved;
            _touch(nx, ny);
          }
        } else if (heat && t.flam[eb] > 0) {
          temp[j] = World._clampT(temp[j] + 120);
          _touch(nx, ny);
        }
      }
    }
  }

  /// Battery: energise idle conductive orthogonal neighbours every step.
  void _batteryEmit(int x, int y, int i) {
    final t = World._t;
    void at(int nx, int ny) {
      if (nx < 0 || ny < 0 || nx >= width || ny >= height) return;
      final j = ny * width + nx;
      if (t.conductive[el[j]] == 0) return;
      final l = life[j];
      if ((l & 7) != 0) return;
      life[j] = (l & ~7) | _head;
      flags[j] |= World._kMoved;
      _touch(nx, ny);
    }

    at(x, y - 1);
    at(x + 1, y);
    at(x, y + 1);
    at(x - 1, y);
  }

  /// Lightning: a head (life >= 100) races downward up to 10 cells per step
  /// leaving a short-lived trail; on impact it energises conductors, dumps
  /// heat and (S3) makes a small blast.
  int _lightning(int x, int y, int i) {
    final l = life[i];
    if (l < 100) {
      if (l <= 1) {
        _transform(i, x, y, El.empty);
        return 2;
      }
      life[i] = l - 1;
      return 1;
    }
    life[i] = 6 + rng.below(4);
    if ((stages & Stage.electricity) == 0) return 1;
    final t = World._t;
    final w = width;
    var cx = x, cy = y;
    for (var k = 0; k < 10; k++) {
      var nx = cx + rng.below(3) - 1;
      final ny = cy + 1;
      if (ny >= height) return 1;
      if (nx < 0 || nx >= w) nx = cx;
      final j = ny * w + nx;
      final b = el[j];
      if (b == El.empty || t.phase[b] == Ph.gas) {
        el[j] = El.lightning;
        temp[j] = 3000;
        life[j] = 6 + rng.below(4);
        shade[j] = rng.byte();
        flags[j] |= World._kMoved;
        _touch(nx, ny);
        cx = nx;
        cy = ny;
        continue;
      }
      // Strike.
      if (t.conductive[b] != 0) {
        _energize(j);
        flags[j] |= World._kMoved;
      }
      if ((stages & Stage.heat) != 0) heatCircle(nx, ny, 2, 1500);
      if ((stages & Stage.reactions) != 0) _explode(cx, cy, 2.0);
      return 1;
    }
    life[cy * w + cx] = 100;
    return 1;
  }
}
