import 'dart:typed_data';

import 'elements.dart';

/// A contact reaction between two elements.
///
/// Evaluated when a cell of [a] (or [b]) is updated and has the other as an
/// orthogonal neighbour; [chance] is per update of either participant.
class Reaction {
  const Reaction(this.a, this.b, this.chance, this.resultA, this.resultB,
      {this.heatDelta = 0, this.eventTag = '', this.spendA = false});

  /// Result value meaning "leave this cell's element unchanged".
  static const int keep = -1;

  final int a;
  final int b;
  final double chance;
  final int resultA;
  final int resultB;

  /// Added to the temperature of both resulting cells.
  final double heatDelta;

  /// Free-form tag for the app (sound/particle hints, discovery book group).
  final String eventTag;

  /// If true and [resultA] is [keep], cell a spends one unit of its life
  /// ("charges") and vanishes when it reaches zero (acid potency).
  final bool spendA;

  /// Stable key for the discovery book, e.g. `lava+water`.
  String get pairKey => '${Elements.all[a].key}+${Elements.all[b].key}';
}

abstract final class Reactions {
  static final List<Reaction> table = _build();

  /// `lookup[a * El.count + b]` = `(index << 1) | reversed`, or -1.
  /// `reversed` = 1 means the current cell plays role b of the reaction.
  static final Int16List lookup = _buildLookup();

  /// Per element: 1 if it takes part in any reaction.
  static final Uint8List reactive = _buildReactive();

  static List<Reaction> _build() {
    final r = <Reaction>[
      const Reaction(El.lava, El.water, 0.5, El.stone, El.steam,
          eventTag: 'quench'),
      const Reaction(El.lava, El.ice, 0.4, El.stone, El.water,
          eventTag: 'quench'),
      const Reaction(El.moltenGlass, El.water, 0.5, El.glass, El.steam,
          eventTag: 'quench'),
      const Reaction(El.moltenMetal, El.water, 0.5, El.metal, El.steam,
          eventTag: 'quench'),
      const Reaction(El.salt, El.water, 0.05, El.empty, El.saltwater,
          eventTag: 'dissolve'),
      const Reaction(El.salt, El.ice, 0.01, Reaction.keep, El.water,
          eventTag: 'deice'),
      const Reaction(El.salt, El.snow, 0.02, Reaction.keep, El.water,
          eventTag: 'deice'),
      const Reaction(El.sand, El.water, 0.003, El.mud, El.empty,
          eventTag: 'mud'),
      const Reaction(El.plant, El.water, 0.02, Reaction.keep, El.plant,
          eventTag: 'grow'),
      const Reaction(El.metal, El.water, 0.0001, El.rust, Reaction.keep,
          eventTag: 'rust'),
      const Reaction(El.metal, El.saltwater, 0.0006, El.rust, Reaction.keep,
          eventTag: 'rust'),
      const Reaction(El.fire, El.water, 0.5, El.steam, Reaction.keep,
          heatDelta: 5, eventTag: 'extinguish'),
      const Reaction(El.fire, El.ice, 0.3, El.empty, El.water,
          eventTag: 'extinguish'),
      const Reaction(El.fire, El.snow, 0.5, El.empty, El.water,
          eventTag: 'extinguish'),
      const Reaction(El.ember, El.water, 0.3, El.ash, El.steam,
          eventTag: 'extinguish'),
      const Reaction(El.smoke, El.water, 0.05, El.empty, Reaction.keep,
          eventTag: 'scrub'),
      // ---- appended for Dustlet v1 (book entries; pair keys are stable) ----
      const Reaction(El.lava, El.snow, 0.5, El.stone, El.steam,
          eventTag: 'quench'),
      const Reaction(El.lava, El.saltwater, 0.5, El.stone, El.salt,
          eventTag: 'quench'),
      const Reaction(El.moltenMetal, El.ice, 0.4, El.metal, El.water,
          eventTag: 'quench'),
      const Reaction(El.moltenWax, El.water, 0.3, El.wax, Reaction.keep,
          eventTag: 'quench'),
      const Reaction(El.saltwater, El.ice, 0.01, Reaction.keep, El.water,
          eventTag: 'deice'),
      const Reaction(El.ember, El.snow, 0.3, El.ash, El.water,
          eventTag: 'extinguish'),
      const Reaction(El.plant, El.ash, 0.01, Reaction.keep, El.plant,
          eventTag: 'grow'),
      const Reaction(El.salt, El.plant, 0.01, Reaction.keep, El.ash,
          eventTag: 'wither'),
    ];
    // Acid dissolves everything that is not acid-proof.
    for (final d in Elements.all) {
      if (d.acidProof) continue;
      r.add(Reaction(El.acid, d.id, 0.04, Reaction.keep, El.empty,
          heatDelta: 4, eventTag: 'dissolve', spendA: true));
    }
    // Sanity: no duplicate pairs (either order).
    final seen = <int>{};
    for (final x in r) {
      final k1 = x.a * El.count + x.b, k2 = x.b * El.count + x.a;
      if (!seen.add(k1) || !seen.add(k2)) {
        throw StateError('Duplicate reaction pair ${x.pairKey}');
      }
    }
    return r;
  }

  static Int16List _buildLookup() {
    final l = Int16List(El.count * El.count)..fillRange(0, El.count * El.count, -1);
    for (var i = 0; i < table.length; i++) {
      final x = table[i];
      l[x.a * El.count + x.b] = i << 1;
      l[x.b * El.count + x.a] = (i << 1) | 1;
    }
    return l;
  }

  static Uint8List _buildReactive() {
    final u = Uint8List(El.count);
    for (final x in table) {
      u[x.a] = 1;
      u[x.b] = 1;
    }
    return u;
  }
}
