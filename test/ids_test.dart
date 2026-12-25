import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

/// Ids are part of the save format. This literal table must never change;
/// new elements are appended only.
const pinned = <int, String>{
  0: 'empty', 1: 'wall', 2: 'sand', 3: 'water', 4: 'stone', 5: 'wood',
  6: 'fire', 7: 'smoke', 8: 'steam', 9: 'ice', 10: 'snow', 11: 'lava',
  12: 'oil', 13: 'gunpowder', 14: 'acid', 15: 'salt', 16: 'saltwater',
  17: 'plant', 18: 'metal', 19: 'glass', 20: 'moltenGlass', 21: 'spark',
  22: 'battery', 23: 'gas', 24: 'nitro', 25: 'c4', 26: 'ash', 27: 'ember',
  28: 'clone', 29: 'void', 30: 'heater', 31: 'cooler', 32: 'mercury',
  33: 'mud', 34: 'rust', 35: 'coal', 36: 'lamp', 37: 'fan', 38: 'seed',
  39: 'lightning', 40: 'moltenMetal', 41: 'wax', 42: 'moltenWax',
  43: 'igniter', 44: 'firework', 45: 'rocket', 46: 'glitter', 47: 'thermite',
  48: 'cloud',
};

void main() {
  test('element ids are pinned', () {
    expect(Elements.all.length, El.count);
    for (final e in pinned.entries) {
      expect(Elements.all[e.key].id, e.key);
      expect(Elements.all[e.key].key, e.value, reason: 'id ${e.key}');
    }
    expect(pinned.length, El.count);
  });

  test('keys unique and registry consistent', () {
    expect(Elements.byKey.length, El.count);
    for (final d in Elements.all) {
      expect(Elements.byKey[d.key], same(d));
    }
  });

  test('all transition targets are valid ids', () {
    for (final d in Elements.all) {
      for (final t in [d.meltTo, d.boilTo, d.freezeTo, d.condenseTo,
          d.igniteTo, d.decayTo, d.decayAltTo]) {
        if (t != null) expect(t, inInclusiveRange(0, El.count - 1));
      }
    }
  });
}
