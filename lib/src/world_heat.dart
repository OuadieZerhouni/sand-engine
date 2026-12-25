part of 'world.dart';

/// S2: explicit heat conduction + ambient relaxation over active chunks.
///
/// Each cell exchanges with its right and lower neighbour (Gauss-Seidel,
/// in place). Pair coefficient k = min(cond_a, cond_b); since every element
/// satisfies cond <= 0.2 * heatCapacity, each side moves at most 20% of the
/// difference per pair, so the scheme cannot overshoot. Border cells also
/// exchange with neighbours in sleeping chunks and wake them on real flux.
extension _Heat on World {
  void _heatPass() {
    final w = width, h = height, cw = chunksX, ch = chunksY;
    final el = this.el;
    final temp = this.temp;
    final t = World._t;
    final cond = t.cond, invCap = t.invCap, cool = t.coolRate;
    final active = _active, timer = _timer;
    const amb = World.ambient;
    const eps = World.wakeEps;
    const sd = World.sleepDelay;

    for (var cy = 0; cy < ch; cy++) {
      final y0 = cy << 4;
      final y1 = y0 + 16 < h ? y0 + 16 : h;
      for (var cx = 0; cx < cw; cx++) {
        final c = cy * cw + cx;
        if (active[c] == 0) continue;
        final x0 = cx << 4;
        final x1 = x0 + 16 < w ? x0 + 16 : w;
        final leftSleeping = cx > 0 && active[c - 1] == 0;
        final upSleeping = cy > 0 && active[c - cw] == 0;
        final rightSleeping = cx + 1 < cw && active[c + 1] == 0;
        final downSleeping = cy + 1 < ch && active[c + cw] == 0;
        var changed = false;

        for (var y = y0; y < y1; y++) {
          final hasDown = y + 1 < h;
          var i = y * w + x0;
          for (var x = x0; x < x1; x++, i++) {
            final e = el[i];
            final ta0 = temp[i];
            var ta = ta0;
            final ca = cond[e];
            final ia = invCap[e];

            // right neighbour
            if (x + 1 < w) {
              final j = i + 1;
              final tb = temp[j];
              final d = tb - ta;
              if (d > 0.01 || d < -0.01) {
                final eb = el[j];
                final cb = cond[eb];
                final k = ca < cb ? ca : cb;
                if (k > 0) {
                  final f = k * d;
                  ta += f * ia;
                  final db = f * invCap[eb];
                  temp[j] = tb - db;
                  if (rightSleeping && x + 1 == x1 && (db > eps || db < -eps)) {
                    timer[c + 1] = sd;
                  }
                }
              }
            }
            // lower neighbour
            if (hasDown) {
              final j = i + w;
              final tb = temp[j];
              final d = tb - ta;
              if (d > 0.01 || d < -0.01) {
                final eb = el[j];
                final cb = cond[eb];
                final k = ca < cb ? ca : cb;
                if (k > 0) {
                  final f = k * d;
                  ta += f * ia;
                  final db = f * invCap[eb];
                  temp[j] = tb - db;
                  if (downSleeping && y + 1 == y1 && (db > eps || db < -eps)) {
                    timer[c + cw] = sd;
                  }
                }
              }
            }
            // left neighbour in a sleeping chunk (otherwise it owns the pair)
            if (leftSleeping && x == x0) {
              final j = i - 1;
              final tb = temp[j];
              final d = tb - ta;
              if (d > 0.01 || d < -0.01) {
                final eb = el[j];
                final cb = cond[eb];
                final k = ca < cb ? ca : cb;
                if (k > 0) {
                  final f = k * d;
                  ta += f * ia;
                  final db = f * invCap[eb];
                  temp[j] = tb - db;
                  if (db > eps || db < -eps) timer[c - 1] = sd;
                }
              }
            }
            // upper neighbour in a sleeping chunk
            if (upSleeping && y == y0) {
              final j = i - w;
              final tb = temp[j];
              final d = tb - ta;
              if (d > 0.01 || d < -0.01) {
                final eb = el[j];
                final cb = cond[eb];
                final k = ca < cb ? ca : cb;
                if (k > 0) {
                  final f = k * d;
                  ta += f * ia;
                  final db = f * invCap[eb];
                  temp[j] = tb - db;
                  if (db > eps || db < -eps) timer[c - cw] = sd;
                }
              }
            }
            // ambient relaxation
            final cr = cool[e];
            if (cr > 0) {
              final da = amb - ta;
              if (da > 0.01 || da < -0.01) ta += da * cr;
            }
            temp[i] = ta;
            if (!changed) {
              final dd = ta - ta0;
              if (dd > eps || dd < -eps) changed = true;
            }
          }
        }
        if (changed) timer[c] = sd;
      }
    }
  }
}
