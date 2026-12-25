part of 'world.dart';

/// Burning structures cave in.
///
/// Static solids never fall in this engine (walls are static by design, as
/// in the genre). The one exception: when fire eats through the wood that
/// tied a wooden structure to the ground, the part left hanging crumbles
/// into embers and falls, instead of floating in mid-air.
///
/// The rule is triggered by combustion only: a wood ignition schedules a
/// pass [World.structureDelay] steps later. The pass finds every static
/// solid connected (8-neighbour, through solids) to something that holds
/// it up: the bottom edge, or a powder or liquid directly underneath. Wood
/// that was held up at the previous pass and no longer is turns to ember.
/// Wood that was never held up (a platform drawn in mid-air) is left alone,
/// so the player's floating creations keep working as before. Costs nothing
/// while no wood burns.
extension _Struct on World {
  void _woodBurnt() {
    if (_structDue < 0) _structDue = World.structureDelay;
  }

  void _structureTick() {
    if (_structDue < 0) return;
    if (--_structDue > 0) return;
    _structDue = -1;
    _structurePass();
  }

  void _structurePass() {
    final w = width, h = height, n = w * h;
    final ph = World._t.phase;
    final held = _held ??= Uint8List(n);
    final seen = _structSeen ??= Uint8List(n);
    final q = _structQueue ??= Int32List(n);
    seen.fillRange(0, n, 0);
    var tail = 0;
    // Seeds: solids standing on the floor, on a powder or on a liquid.
    for (var y = 0; y < h; y++) {
      var i = y * w;
      final last = y == h - 1;
      for (var x = 0; x < w; x++, i++) {
        if (ph[el[i]] != Ph.solid) continue;
        if (!last) {
          final b = ph[el[i + w]];
          if (b != Ph.powder && b != Ph.liquid) continue;
        }
        seen[i] = 1;
        q[tail++] = i;
      }
    }
    var head = 0;
    while (head < tail) {
      final i = q[head++];
      final x = i % w, y = i ~/ w;
      for (var dy = -1; dy <= 1; dy++) {
        final ny = y + dy;
        if (ny < 0 || ny >= h) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final nx = x + dx;
          if (nx < 0 || nx >= w || (dx == 0 && dy == 0)) continue;
          final j = ny * w + nx;
          if (seen[j] != 0 || ph[el[j]] != Ph.solid) continue;
          seen[j] = 1;
          q[tail++] = j;
        }
      }
    }
    // Wood that lost its hold crumbles; everything else just updates the
    // record of what is held. While embers are still about (they fall and
    // burn for seconds after the last ignition, and can cut a beam), check
    // again a little later.
    var embers = false;
    for (var i = 0; i < n; i++) {
      final e = el[i];
      if (e != El.wood) {
        held[i] = 0;
        if (e == El.ember) embers = true;
      } else if (seen[i] != 0) {
        held[i] = 1;
      } else if (held[i] != 0) {
        held[i] = 0;
        final x = i % w, y = i ~/ w;
        _transform(i, x, y, El.ember);
        if (temp[i] < 650) temp[i] = 650;
        embers = true;
      }
    }
    if (embers) _structDue = World.structureDelay * 2;
  }
}
