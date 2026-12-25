part of 'world.dart';

/// S4: coarse air (4×4 cells per air cell): pressure + velocity.
///
/// Per step: semi-Lagrangian self-advection of velocity, velocity from the
/// pressure gradient, pressure from velocity divergence, light smoothing and
/// decay. Air cells that are mostly solid are walls (zero velocity, no
/// pressure flow); the grid edge is closed. The whole pass is skipped while
/// the air is calm and no fan ran last step.
extension _Air on World {
  void _airStep() {
    final fanPrev = _fanSeenPrev;
    if (!_airActive && !fanPrev) return;
    final w = airW, h = airH;
    final p = pressure, u = vx, v = vy, p2 = _p2, u2 = _vx2, v2 = _vy2;
    final blk = _airBlocked;
    if ((stepCount & 7) == 0 || !_airBlockedValid) _computeAirBlocked();

    // 1. Advect velocity (and pressure) by velocity. Velocity is in cells per
    //    step; one air cell = 4 cells.
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final ai = y * w + x;
        if (blk[ai] != 0) {
          u2[ai] = 0;
          v2[ai] = 0;
          p2[ai] = 0;
          continue;
        }
        var sx = x - u[ai] * 0.25;
        var sy = y - v[ai] * 0.25;
        if (sx < 0) sx = 0;
        if (sy < 0) sy = 0;
        if (sx > w - 1) sx = (w - 1).toDouble();
        if (sy > h - 1) sy = (h - 1).toDouble();
        final x0 = sx.toInt(), y0 = sy.toInt();
        final x1 = x0 + 1 < w ? x0 + 1 : x0;
        final y1 = y0 + 1 < h ? y0 + 1 : y0;
        final fx = sx - x0, fy = sy - y0;
        final a = y0 * w + x0, b = y0 * w + x1, c = y1 * w + x0, d = y1 * w + x1;
        final w00 = (1 - fx) * (1 - fy), w10 = fx * (1 - fy);
        final w01 = (1 - fx) * fy, w11 = fx * fy;
        u2[ai] = u[a] * w00 + u[b] * w10 + u[c] * w01 + u[d] * w11;
        v2[ai] = v[a] * w00 + v[b] * w10 + v[c] * w01 + v[d] * w11;
        p2[ai] = p[a] * w00 + p[b] * w10 + p[c] * w01 + p[d] * w11;
      }
    }

    // 2. Pressure gradient accelerates air; light viscosity; decay.
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final ai = y * w + x;
        if (blk[ai] != 0) {
          u[ai] = 0;
          v[ai] = 0;
          continue;
        }
        final pc = p2[ai];
        final pl = (x > 0 && blk[ai - 1] == 0) ? p2[ai - 1] : pc;
        final pr = (x + 1 < w && blk[ai + 1] == 0) ? p2[ai + 1] : pc;
        final pu = (y > 0 && blk[ai - w] == 0) ? p2[ai - w] : pc;
        final pd = (y + 1 < h && blk[ai + w] == 0) ? p2[ai + w] : pc;
        var nu = u2[ai] + (pl - pr) * 0.12;
        var nv = v2[ai] + (pu - pd) * 0.12;
        // closed borders
        if ((x == 0 && nu < 0) || (x == w - 1 && nu > 0)) nu = 0;
        if ((y == 0 && nv < 0) || (y == h - 1 && nv > 0)) nv = 0;
        u[ai] = World._clampV(nu * 0.985);
        v[ai] = World._clampV(nv * 0.985);
      }
    }

    // 3. Divergence changes pressure; smooth + decay. Track activity.
    var maxMag = 0.0;
    final cw = chunksX;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final ai = y * w + x;
        if (blk[ai] != 0) {
          p[ai] = 0;
          continue;
        }
        final ul = (x > 0 && blk[ai - 1] == 0) ? u[ai - 1] : 0.0;
        final ur = (x + 1 < w && blk[ai + 1] == 0) ? u[ai + 1] : 0.0;
        final vu = (y > 0 && blk[ai - w] == 0) ? v[ai - w] : 0.0;
        final vd = (y + 1 < h && blk[ai + w] == 0) ? v[ai + w] : 0.0;
        final div = (ur - ul + vd - vu) * 0.5;
        var np = (p2[ai] - div * 0.25) * 0.97;
        if (np > 64) np = 64;
        if (np < -64) np = -64;
        p[ai] = np;
        final mag = u[ai].abs() + v[ai].abs();
        final m = mag + np.abs() * 0.1;
        if (m > maxMag) maxMag = m;
        // Wind strong enough to move cells keeps the chunk awake.
        if (mag > 0.35) _timer[(y >> 2) * cw + (x >> 2)] = World.sleepDelay;
      }
    }

    if (maxMag < 0.02 && !fanPrev) {
      p.fillRange(0, p.length, 0);
      u.fillRange(0, u.length, 0);
      v.fillRange(0, v.length, 0);
      _airActive = false;
    } else {
      _airActive = true;
    }
  }

  void _computeAirBlocked() {
    final w = width, h = height;
    final solid = World._t.isSolidLike;
    final blk = _airBlocked;
    for (var ay = 0; ay < airH; ay++) {
      final y0 = ay << 2;
      final y1 = y0 + 4 < h ? y0 + 4 : h;
      for (var ax = 0; ax < airW; ax++) {
        final x0 = ax << 2;
        final x1 = x0 + 4 < w ? x0 + 4 : w;
        var n = 0, tot = 0;
        for (var y = y0; y < y1; y++) {
          final row = y * w;
          for (var x = x0; x < x1; x++) {
            tot++;
            if (solid[el[row + x]] != 0) n++;
          }
        }
        blk[ay * airW + ax] = (n * 4 >= tot * 3) ? 1 : 0;
      }
    }
    _airBlockedValid = true;
  }

  /// Explosion shock: raise pressure and push air outward.
  void _airBlast(int cx, int cy, double power) {
    final acx = cx >> 2, acy = cy >> 2;
    final ar = (power / 4).ceil() + 1;
    for (var y = acy - ar; y <= acy + ar; y++) {
      if (y < 0 || y >= airH) continue;
      for (var x = acx - ar; x <= acx + ar; x++) {
        if (x < 0 || x >= airW) continue;
        final dx = (x - acx).toDouble(), dy = (y - acy).toDouble();
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist > ar) continue;
        final f = 1.0 - dist / (ar + 1);
        final ai = y * airW + x;
        var np = pressure[ai] + power * 1.5 * f;
        if (np > 64) np = 64;
        pressure[ai] = np;
        if (dist > 0) {
          vx[ai] = World._clampV(vx[ai] + dx / dist * power * 0.6 * f);
          vy[ai] = World._clampV(vy[ai] + dy / dist * power * 0.6 * f);
        }
      }
    }
    _airActive = true;
  }
}
