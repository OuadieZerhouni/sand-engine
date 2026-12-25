part of 'world.dart';

/// S3: contact reactions, ignition, explosions and the small set of special
/// per-element behaviours.
extension _React on World {
  /// 0 = no reactive neighbour, 1 = reactive neighbour but roll failed,
  /// 2 = reacted (cell consumed for this step).
  int _tryReact(int x, int y, int i, int e) {
    final lookup = Reactions.lookup;
    final base = e * El.count;
    final start = rng.two();
    final w = width, h = height;
    for (var k = 0; k < 4; k++) {
      final d = (start + k) & 3;
      int nx = x, ny = y;
      switch (d) {
        case 0:
          ny = y - 1;
        case 1:
          nx = x + 1;
        case 2:
          ny = y + 1;
        default:
          nx = x - 1;
      }
      if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
      final j = ny * w + nx;
      final code = lookup[base + el[j]];
      if (code < 0) continue;
      final idx = code >> 1;
      final r = Reactions.table[idx];
      if (rng.nextDouble() >= r.chance) return 1;
      if ((code & 1) == 0) {
        _applyReaction(r, idx, i, x, y, j, nx, ny);
      } else {
        _applyReaction(r, idx, j, nx, ny, i, x, y);
      }
      return 2;
    }
    return 0;
  }

  void _applyReaction(
      Reaction r, int idx, int ia, int xa, int ya, int ib, int xb, int yb) {
    if (r.resultA != Reaction.keep) {
      _spawn(ia, xa, ya, r.resultA);
    } else if (r.spendA) {
      final l = life[ia] - 1;
      if (l <= 0) {
        _spawn(ia, xa, ya, El.empty);
      } else {
        life[ia] = l;
      }
    }
    if (r.resultB != Reaction.keep) _spawn(ib, xb, yb, r.resultB);
    if (r.heatDelta != 0) {
      temp[ia] = World._clampT(temp[ia] + r.heatDelta);
      temp[ib] = World._clampT(temp[ib] + r.heatDelta);
    }
    flags[ia] |= World._kMoved;
    flags[ib] |= World._kMoved;
    _touch(xa, ya);
    _touch(xb, yb);
    if (_reactionSeen[idx] == 0) {
      _reactionSeen[idx] = 1;
      _emit(SimEvent(SimEventType.reactionFirst, xa, ya,
          from: r.a, to: r.b, pairKey: r.pairKey, tag: r.eventTag));
    }
  }

  void _ignite(int i, int x, int y, int e) {
    final t = World._t;
    final to = t.ignTo[e];
    if (to == kExplode) {
      _explode(x, y, t.power[e]);
      return;
    }
    if (e == El.wood) _woodBurnt();
    final tc = temp[i];
    _transform(i, x, y, to);
    final ft = t.defaultTemp[to];
    if (tc < ft) temp[i] = ft;
    _emit(SimEvent(SimEventType.ignite, x, y, from: e, to: to));
  }

  /// Radius blast: destroys weak solids in the core, turns open space into a
  /// fireball, heats everything in range and (S4) pushes the air grid.
  void _explode(int cx, int cy, double power) {
    final ci = cy * width + cx;
    _emit(SimEvent(SimEventType.explosion, cx, cy, power: power));
    if (_explosionsThisStep >= World.explosionBudget) {
      // Over budget: degrade to a hot fire cell (still chains via heat).
      _spawn(ci, cx, cy, El.fire);
      temp[ci] = 1500;
      return;
    }
    _explosionsThisStep++;
    final t = World._t;
    final r = power.round() < 1 ? 1 : power.round();
    final r2 = r * r;
    final inner2 = (r * 0.6) * (r * 0.6);
    final heatStage = (stages & Stage.heat) != 0;
    final w = width;
    for (var y = math.max(0, cy - r); y <= math.min(height - 1, cy + r); y++) {
      final dy = y - cy;
      for (var x = math.max(0, cx - r); x <= math.min(w - 1, cx + r); x++) {
        final dx = x - cx;
        final d2 = dx * dx + dy * dy;
        if (d2 > r2) continue;
        final j = y * w + x;
        final e = el[j];
        if (t.hardness[e] == 255) continue;
        final p = t.phase[e];
        if (d2 <= inner2) {
          if (p == Ph.empty || p == Ph.gas) {
            if (rng.nextDouble() < 0.65) _spawn(j, x, y, El.fire);
          } else if (p == Ph.solid && t.power[e] == 0 && t.hardness[e] < power) {
            _spawn(j, x, y, rng.coin ? El.fire : El.empty);
          } else if ((p == Ph.powder || (p == Ph.liquid && rng.coin)) &&
              t.power[e] == 0) {
            // Ejecta: throw loose material up and out of the crater
            // (a swap with an empty cell, so mass is preserved).
            final tx = cx + rng.below(3 * r + 1) - (3 * r >> 1);
            final ty = cy - 1 - rng.below(2 * r);
            if (tx >= 0 && tx < w && ty >= 0) {
              final k = ty * w + tx;
              if (el[k] == El.empty) _swap(j, x, y, k, tx, ty);
            }
          }
        }
        if (heatStage) {
          final f = 1.0 - d2 / (r2 + 1);
          temp[j] = World._clampT(temp[j] + 900 * f);
        }
        flags[j] |= World._kMoved;
        _touch(x, y);
      }
    }
    _spawn(ci, cx, cy, El.fire);
    temp[ci] = 1500;
    if ((stages & Stage.air) != 0) _airBlast(cx, cy, power);
  }

  /// Pick a random orthogonal neighbour index or -1 if out of bounds.
  @pragma('vm:prefer-inline')
  int _randNeighbour(int x, int y, int i) {
    switch (rng.two()) {
      case 0:
        return y > 0 ? i - width : -1;
      case 1:
        return x + 1 < width ? i + 1 : -1;
      case 2:
        return y + 1 < height ? i + width : -1;
      default:
        return x > 0 ? i - 1 : -1;
    }
  }

  /// Returns 0 = nothing, 1 = keep chunk awake, 2 = cell consumed this step.
  int _behave(int b, int x, int y, int i, int e) {
    final st = stages;
    final t = World._t;
    switch (b) {
      case Bh.fire:
        if ((st & Stage.reactions) == 0) return 0;
        if (temp[i] < 900) temp[i] = 900;
        final j = _randNeighbour(x, y, i);
        if (j >= 0) {
          final eb = el[j];
          final fl = t.flam[eb];
          if (fl > 0 && rng.nextDouble() < fl * 0.3) {
            _ignite(j, j % width, j ~/ width, eb);
          }
        }
        return 1;
      case Bh.ember:
        if ((st & Stage.reactions) == 0) return 0;
        if (temp[i] < 650) temp[i] = 650;
        if (y > 0 && el[i - width] == El.empty && rng.nextDouble() < 0.04) {
          _spawn(i - width, x, y - 1, El.fire);
        }
        final j = _randNeighbour(x, y, i);
        if (j >= 0) {
          final eb = el[j];
          final fl = t.flam[eb];
          if (fl > 0 && rng.nextDouble() < fl * 0.1) {
            _ignite(j, j % width, j ~/ width, eb);
          }
        }
        return 1;
      case Bh.clone:
        if ((st & Stage.reactions) == 0) return 0;
        final src = life[i];
        if (src == 0) {
          // Capture the first thing touching any side.
          var cap = _cloneCandidate(x, y - 1);
          if (cap == 0) cap = _cloneCandidate(x + 1, y);
          if (cap == 0) cap = _cloneCandidate(x, y + 1);
          if (cap == 0) cap = _cloneCandidate(x - 1, y);
          if (cap == 0) return 0;
          life[i] = cap;
          return 1;
        }
        final j = _randNeighbour(x, y, i);
        if (j >= 0 && el[j] == El.empty) {
          _spawn(j, j % width, j ~/ width, src);
        }
        return 1;
      case Bh.voidSink:
        if ((st & Stage.reactions) == 0) return 0;
        _voidAt(x, y - 1);
        _voidAt(x + 1, y);
        _voidAt(x, y + 1);
        _voidAt(x - 1, y);
        return 0;
      case Bh.heater:
        if ((st & Stage.heat) == 0) return 0;
        if (temp[i] < 450) temp[i] = 450;
        return 0;
      case Bh.cooler:
        if ((st & Stage.heat) == 0) return 0;
        if (temp[i] > -60) temp[i] = -60;
        return 0;
      case Bh.plant:
        if ((st & Stage.reactions) == 0) return 0;
        final l = life[i];
        if (l <= 0) return 0;
        if (rng.nextDouble() < 0.08) {
          final nx = x + rng.below(3) - 1, ny = y - 1;
          if (ny >= 0 && nx >= 0 && nx < width) {
            final j = ny * width + nx;
            if (el[j] == El.empty) {
              _spawn(j, nx, ny, El.plant);
              life[j] = l - 1;
              // Occasionally keep a bud here so the stalk branches.
              life[i] = rng.nextDouble() < 0.12 ? (l - 1) >> 1 : 0;
            }
          }
        }
        return 1;
      case Bh.seed:
        if ((st & Stage.reactions) == 0) return 0;
        if (y + 1 >= height) return 0;
        final below = el[i + width];
        if (below != El.sand && below != El.mud) return 0;
        var watered = below == El.mud;
        if (!watered) {
          final j = _findNeighbour(x, y, i, El.water);
          if (j >= 0) {
            _spawn(j, j % width, j ~/ width, El.empty);
            watered = true;
          }
        }
        if (!watered) return 0;
        _transform(i, x, y, El.plant);
        life[i] = 12 + rng.below(14);
        return 2;
      case Bh.fan:
        if ((st & Stage.air) == 0) return 0;
        // Blow upward: a jet through this air cell and three above it.
        var ai = (y >> 2) * airW + (x >> 2);
        var f = 0.25;
        for (var k = 0; k < 4 && ai >= 0; k++) {
          vy[ai] = World._clampV(vy[ai] - f);
          ai -= airW;
          f *= 0.75;
        }
        _airActive = true;
        _fanSeen = true;
        return 1;
      case Bh.spark:
        if ((st & Stage.electricity) == 0) return 0;
        _spreadSpark(x, y, i);
        return 1;
      case Bh.battery:
        if ((st & Stage.electricity) == 0) return 0;
        _batteryEmit(x, y, i);
        return 1;
      case Bh.lightning:
        return _lightning(x, y, i);
      case Bh.rocket:
        if ((st & Stage.reactions) == 0) return 0;
        return _rocket(x, y, i);
      case Bh.glitter:
        if ((st & Stage.movement) == 0) return 1;
        // Drift down slowly, a little sideways.
        if (y + 1 < height && rng.nextDouble() < 0.45) {
          var nx = x;
          final roll = rng.two();
          if (roll == 0 && x > 0) nx = x - 1;
          if (roll == 1 && x + 1 < width) nx = x + 1;
          final j = (y + 1) * width + nx;
          if (el[j] == El.empty) _swap(i, x, y, j, nx, y + 1);
        }
        return 2;
      case Bh.cloud:
        if ((st & Stage.reactions) == 0) return 0;
        if (y + 1 < height &&
            el[i + width] == El.empty &&
            rng.nextDouble() < 0.004) {
          _spawn(i + width, x, y + 1, temp[i] < 0 ? El.snow : El.water);
        }
        return 1;
    }
    return 0;
  }

  /// Firework rocket: climbs up to 2 cells per step leaving sparks of fire,
  /// then bursts into a ring of coloured glitter when its fuse runs out or
  /// it hits something.
  int _rocket(int x, int y, int i) {
    final l = life[i] - 1;
    var cx = x, cy = y, ci = i;
    var blocked = false;
    for (var k = 0; k < 2; k++) {
      if (cy == 0) {
        blocked = true;
        break;
      }
      var nx = cx;
      if (rng.nextDouble() < 0.12) {
        nx = cx + (rng.coin ? 1 : -1);
        if (nx < 0 || nx >= width) nx = cx;
      }
      final j = (cy - 1) * width + nx;
      final b = el[j];
      final pb = World._t.phase[b];
      if (b == El.empty || pb == Ph.gas || b == El.fire || b == El.glitter) {
        _swap(ci, cx, cy, j, nx, cy - 1);
        ci = j;
        cx = nx;
        cy--;
      } else if (b == El.rocket || b == El.firework) {
        // Queued in a tube behind another rocket or unlit charge: wait
        // (the fuse still burns) instead of bursting on the ground.
        break;
      } else {
        blocked = true;
        break;
      }
    }
    if (cy + 1 < height) {
      final tail = ci + width;
      if (el[tail] == El.empty && rng.nextDouble() < 0.7) {
        _spawn(tail, cx, cy + 1, El.fire);
        life[tail] = 5 + rng.below(8);
      }
    }
    life[ci] = l;
    if (l <= 0 || blocked) _burst(cx, cy, ci);
    return 2;
  }

  /// A firework burst: a ring of glitter (one or two hues per burst), a
  /// small air shock and an explosion event (power 2, for sound/haptics).
  void _burst(int cx, int cy, int ci) {
    final r = 5 + rng.below(4);
    final r2 = r * r, in2 = (r - 3) * (r - 3);
    final hueA = rng.below(8), hueB = rng.below(8);
    _spawn(ci, cx, cy, El.glitter);
    for (var y = math.max(0, cy - r); y <= math.min(height - 1, cy + r); y++) {
      final dy = y - cy;
      for (var x = math.max(0, cx - r); x <= math.min(width - 1, cx + r); x++) {
        final dx = x - cx;
        final d2 = dx * dx + dy * dy;
        if (d2 > r2) continue;
        final j = y * width + x;
        if (el[j] != El.empty) continue;
        final p = d2 >= in2 ? 0.75 : 0.12;
        if (rng.nextDouble() >= p) continue;
        _spawn(j, x, y, El.glitter);
        final hue = rng.coin ? hueA : hueB;
        shade[j] = (hue << 5) | (shade[j] & 31);
      }
    }
    _emit(SimEvent(SimEventType.explosion, cx, cy, power: 2));
    if ((stages & Stage.air) != 0) _airBlast(cx, cy, 2);
  }

  /// Element at (x,y) if a clone may capture it, else 0.
  int _cloneCandidate(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return 0;
    final e = el[y * width + x];
    if (e == El.clone || e == El.voidEl || e == El.wall) return 0;
    return e;
  }

  void _voidAt(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    final j = y * width + x;
    final e = el[j];
    if (e == El.empty || e == El.wall || e == El.voidEl || e == El.clone) {
      return;
    }
    el[j] = El.empty;
    temp[j] = World.ambient;
    life[j] = 0;
    _touch(x, y);
  }

  /// First 8-neighbour holding element [id], or -1.
  int _findNeighbour(int x, int y, int i, int id) {
    for (var dy = -1; dy <= 1; dy++) {
      final ny = y + dy;
      if (ny < 0 || ny >= height) continue;
      for (var dx = -1; dx <= 1; dx++) {
        final nx = x + dx;
        if ((dx == 0 && dy == 0) || nx < 0 || nx >= width) continue;
        final j = ny * width + nx;
        if (el[j] == id) return j;
      }
    }
    return -1;
  }
}
