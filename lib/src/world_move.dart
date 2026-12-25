part of 'world.dart';

/// S1: the per-cell update pass and phase movement rules.
extension _Update on World {
  void _updatePass() {
    final w = width, h = height, cw = chunksX;
    final el = this.el, flags = this.flags, active = _active, timer = _timer;
    final sc = stepCount;
    for (var y = h - 1; y >= 0; y--) {
      final crow = (y >> 4) * cw;
      final ltr = ((y + sc) & 1) == 0;
      final rowBase = y * w;
      for (var k = 0; k < cw; k++) {
        final cx = ltr ? k : cw - 1 - k;
        final c = crow + cx;
        if (active[c] == 0) continue;
        final x0 = cx << 4;
        final x1 = x0 + 16 < w ? x0 + 16 : w;
        var busy = false;
        if (ltr) {
          for (var x = x0; x < x1; x++) {
            final i = rowBase + x;
            final e = el[i];
            if (e == 0 || (flags[i] & World._kMoved) != 0) continue;
            if (_updateCell(x, y, i, e)) busy = true;
          }
        } else {
          for (var x = x1 - 1; x >= x0; x--) {
            final i = rowBase + x;
            final e = el[i];
            if (e == 0 || (flags[i] & World._kMoved) != 0) continue;
            if (_updateCell(x, y, i, e)) busy = true;
          }
        }
        if (busy) timer[c] = World.sleepDelay;
      }
    }
  }

  /// Returns true if the cell should keep its chunk awake even though it did
  /// not visibly change (pending reaction, decaying life, drifting toward a
  /// transition threshold, electric activity).
  bool _updateCell(int x, int y, int i, int e) {
    final t = World._t;
    final st = stages;
    var busy = false;

    // -- temperature-driven transitions (S2) / ignition (S3) --
    if ((st & Stage.heat) != 0) {
      final tc = temp[i];
      final up = t.upT[e];
      if (tc > up) {
        _phaseChange(i, x, y, e, t.upTo[e]);
        return true;
      }
      final down = t.downT[e];
      if (tc < down) {
        _phaseChange(i, x, y, e, t.downTo[e]);
        return true;
      }
      if (tc > t.ignT[e]) {
        busy = true;
        if ((st & Stage.reactions) != 0 && rng.nextDouble() < t.flam[e]) {
          _ignite(i, x, y, e);
          return true;
        }
      }
      if ((tc < up && World.ambient > up) ||
          (tc > down && World.ambient < down)) {
        busy = true;
      }
    }

    // -- lifetime decay (S1: gases dissipate) --
    final dt = t.decayTo[e];
    if (dt >= 0) {
      busy = true;
      final l = life[i] - 1;
      if (l <= 0) {
        var to = dt;
        final alt = t.decayAltTo[e];
        if (alt >= 0 && rng.nextDouble() < t.decayAlt[e]) to = alt;
        _transform(i, x, y, to);
        return true;
      }
      life[i] = l;
    }

    // -- contact reactions (S3) --
    if ((st & Stage.reactions) != 0 && Reactions.reactive[e] != 0) {
      final r = _tryReact(x, y, i, e);
      if (r == 2) return true;
      if (r == 1) busy = true;
    }

    // -- special behaviours --
    final b = t.behavior[e];
    if (b != Bh.none) {
      final r = _behave(b, x, y, i, e);
      if (r == 2) return true;
      if (r == 1) busy = true;
    }

    // -- electricity (S5) --
    if ((st & Stage.electricity) != 0 &&
        t.conductive[e] != 0 &&
        life[i] != 0) {
      _elecStep(x, y, i, e);
      busy = true;
    }

    // -- movement (S1) --
    if ((st & Stage.movement) != 0) {
      final p = t.phase[e];
      if (p == Ph.solid) return busy;
      if (_airActive && (st & Stage.air) != 0 && _airPush(x, y, i, e)) {
        return busy;
      }
      switch (p) {
        case Ph.powder:
          _movePowder(x, y, i, e);
        case Ph.liquid:
          _moveLiquid(x, y, i, e);
        case Ph.gas:
          _moveGas(x, y, i, e);
        case Ph.energy:
          if (e == El.fire) _moveFire(x, y, i);
      }
    }
    return busy;
  }

  void _phaseChange(int i, int x, int y, int from, int to) {
    _transform(i, x, y, to);
    _emit(SimEvent(SimEventType.phaseChange, x, y, from: from, to: to));
  }

  @pragma('vm:prefer-inline')
  void _swap(int i, int x, int y, int j, int x2, int y2) {
    final el = this.el;
    final e = el[i];
    el[i] = el[j];
    el[j] = e;
    final tt = temp[i];
    temp[i] = temp[j];
    temp[j] = tt;
    final l = life[i];
    life[i] = life[j];
    life[j] = l;
    final s = shade[i];
    shade[i] = shade[j];
    shade[j] = s;
    flags[i] |= World._kMoved;
    flags[j] |= World._kMoved;
    _touch(x, y);
    _touch(x2, y2);
  }

  /// Fall straight down (accelerated through empty space) or displace a
  /// lighter fluid below. Returns true if moved.
  @pragma('vm:prefer-inline')
  bool _fall(int x, int y, int i, int base) {
    if (y + 1 >= height) return false;
    final w = width;
    final j = i + w;
    final b = el[j];
    if (b == El.empty) {
      var dst = j, dy = 1;
      while (dy < World.maxFall && y + dy + 1 < height && el[dst + w] == 0) {
        dst += w;
        dy++;
      }
      _swap(i, x, y, dst, x, y + dy);
      return true;
    }
    final d = World._t.displace[base + b];
    if (d != 0 && (d == 255 || rng.byte() < d)) {
      _swap(i, x, y, j, x, y + 1);
      return true;
    }
    return false;
  }

  /// Diagonal move down (dy=1) or up (dy=-1). Refuses to squeeze between two
  /// diagonally touching solids.
  @pragma('vm:prefer-inline')
  bool _tryDiag(int x, int y, int i, int base, int dir, int dy) {
    final nx = x + dir, ny = y + dy;
    if (nx < 0 || nx >= width || ny < 0 || ny >= height) return false;
    final t = World._t;
    if (t.isSolidLike[el[i + dir]] != 0) return false;
    final j = i + dy * width + dir;
    final d = t.displace[base + el[j]];
    if (d == 0 || (d != 255 && rng.byte() >= d)) return false;
    _swap(i, x, y, j, nx, ny);
    return true;
  }

  void _movePowder(int x, int y, int i, int e) {
    final base = e * El.count;
    if (_fall(x, y, i, base)) return;
    if (y + 1 >= height) return;
    final visc = World._t.viscosity[e];
    if (visc > 0 && rng.nextDouble() < visc) return;
    final dir = rng.coin ? 1 : -1;
    if (_tryDiag(x, y, i, base, dir, 1)) return;
    _tryDiag(x, y, i, base, -dir, 1);
  }

  void _moveLiquid(int x, int y, int i, int e) {
    final base = e * El.count;
    if (_fall(x, y, i, base)) return;
    final t = World._t;
    final visc = t.viscosity[e];
    if (visc > 0 && rng.nextDouble() < visc) return;
    final dir = rng.coin ? 1 : -1;
    final h = height, w = width;
    final hasBelow = y + 1 < h;
    if (hasBelow) {
      if (_tryDiag(x, y, i, base, dir, 1)) return;
      if (_tryDiag(x, y, i, base, -dir, 1)) return;
    }
    // Lateral: scan up to `flow` cells for a drop; only move if one exists,
    // so flat surfaces settle (and their chunks can sleep).
    final flow = t.flow[e];
    final disp = t.displace;
    final phase = t.phase;
    for (var pass = 0; pass < 2; pass++) {
      final sd = pass == 0 ? dir : -dir;
      for (var k = 1; k <= flow; k++) {
        final nx = x + sd * k;
        if (nx < 0 || nx >= w) break;
        final j = i + sd * k;
        final b = el[j];
        if (b != El.empty && phase[b] != Ph.gas) break;
        if (!hasBelow) break; // bottom row: no drop possible, stay put

        if (disp[base + el[j + w]] != 0) {
          _swap(i, x, y, j, nx, y);
          return;
        }
      }
    }
  }

  void _moveGas(int x, int y, int i, int e) {
    final base = e * El.count;
    final r = rng.rollAndBits();
    final roll = r >> 2;
    var dx = 0, dy = -1;
    if (roll < 9) {
      // straight up
    } else if (roll < 12) {
      dx = (r & 1) == 0 ? 1 : -1;
    } else if (roll < 15) {
      dx = (r & 1) == 0 ? 1 : -1;
      dy = 0;
    } else {
      dy = 1;
    }
    if (_gasStep(x, y, i, base, dx, dy)) return;
    if (dx == 0 && dy == -1) {
      _gasStep(x, y, i, base, (r & 2) == 0 ? 1 : -1, 0);
    }
  }

  @pragma('vm:prefer-inline')
  bool _gasStep(int x, int y, int i, int base, int dx, int dy) {
    final nx = x + dx, ny = y + dy;
    if (nx < 0 || nx >= width || ny < 0 || ny >= height) return false;
    final j = i + dy * width + dx;
    final b = el[j];
    if (dx != 0 && dy != 0 && World._t.isSolidLike[el[i + dx]] != 0) {
      return false;
    }
    if (b != El.empty) {
      final d = World._t.displace[base + b];
      if (d == 0 || (d != 255 && rng.byte() >= d)) return false;
    }
    _swap(i, x, y, j, nx, ny);
    return true;
  }

  void _moveFire(int x, int y, int i) {
    final r = rng.rollAndBits();
    final roll = r >> 2;
    int dx, dy;
    if (roll < 7) {
      dx = 0;
      dy = -1;
    } else if (roll < 10) {
      dx = (r & 1) == 0 ? 1 : -1;
      dy = -1;
    } else if (roll < 12) {
      dx = (r & 1) == 0 ? 1 : -1;
      dy = 0;
    } else {
      return;
    }
    final nx = x + dx, ny = y + dy;
    if (nx < 0 || nx >= width || ny < 0) return;
    final j = i + dy * width + dx;
    if (el[j] != El.empty) return;
    _swap(i, x, y, j, nx, ny);
  }

  /// Air drag: light cells follow the coarse air velocity.
  bool _airPush(int x, int y, int i, int e) {
    final ai = (y >> 2) * airW + (x >> 2);
    final ax = vx[ai], ay = vy[ai];
    final aax = ax.abs(), aay = ay.abs();
    final sp = aax + aay;
    if (sp < 0.35) return false;
    final t = World._t;
    final p = (sp - 0.35) * t.airPush[e];
    if (rng.nextDouble() >= p) return false;
    var dx = 0, dy = 0;
    if (rng.nextDouble() * sp < aax) {
      dx = ax > 0 ? 1 : -1;
    } else {
      dy = ay > 0 ? 1 : -1;
    }
    final nx = x + dx, ny = y + dy;
    if (nx < 0 || nx >= width || ny < 0 || ny >= height) return false;
    final j = i + dy * width + dx;
    final b = el[j];
    if (b != El.empty) {
      if (t.phase[e] == Ph.gas || t.phase[b] != Ph.gas) return false;
    }
    _swap(i, x, y, j, nx, ny);
    return true;
  }
}
