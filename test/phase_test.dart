import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

/// Fill a small world entirely with [id] at temperature [t].
World filled(int id, double t, {int stages = Stage.all}) {
  final w = World(9, 9, seed: 11, stages: stages);
  for (var i = 0; i < w.el.length; i++) {
    w.el[i] = id;
    w.temp[i] = t;
  }
  w.wakeAll();
  return w;
}

void main() {
  group('phase changes (one per transition in the element table)', () {
    for (final d in Elements.all) {
      if (d.upAt != null) {
        test('${d.key} -> ${Elements.all[d.upTo!].key} above ${d.upAt}', () {
          final w = filled(d.id, d.upAt! + 30,
              stages: Stage.movement | Stage.heat);
          w.step();
          final c = w.index(4, 4);
          expect(w.el[c], d.upTo);
          final ev = w.drainEvents();
          expect(
              ev.any((e) =>
                  e.type == SimEventType.phaseChange &&
                  e.from == d.id &&
                  e.to == d.upTo),
              isTrue);
        });
      }
      if (d.downAt != null) {
        test('${d.key} -> ${Elements.all[d.downTo!].key} below ${d.downAt}',
            () {
          final w = filled(d.id, d.downAt! - 30,
              stages: Stage.movement | Stage.heat);
          w.step();
          expect(w.el[w.index(4, 4)], d.downTo);
          expect(
              w.drainEvents().any((e) =>
                  e.type == SimEventType.phaseChange && e.from == d.id),
              isTrue);
        });
      }
    }
  });

  group('ignition (one per flammable element)', () {
    for (final d in Elements.all) {
      if (d.igniteAt == null) continue;
      test('${d.key} ignites above ${d.igniteAt}', () {
        // Just above ignition but below any melt point the element has.
        var t = d.igniteAt! + 20;
        final w = filled(d.id, t);
        final c = w.index(4, 4);
        var ok = false;
        for (var s = 0; s < 400 && !ok; s++) {
          w.step();
          for (final e in w.drainEvents()) {
            if (d.explosivePower > 0 && e.type == SimEventType.explosion) {
              ok = true;
            }
            // Elements that melt first (wax) ignite as their melt product.
            final from = d.upAt != null && d.upAt! < d.igniteAt!
                ? d.upTo
                : d.id;
            if (e.type == SimEventType.ignite && e.from == from) ok = true;
          }
        }
        expect(ok, isTrue);
        if (d.explosivePower == 0) {
          // something burnt in the middle
          expect(w.el[c] == d.id && w.count(d.id) == 81, isFalse);
        }
      });
    }
  });

  test('melting a mixed heap: sand -> molten glass -> glass on cooling', () {
    final w = World(20, 20, seed: 3, stages: Stage.movement | Stage.heat);
    w.paintCircle(10, 17, 2, El.sand);
    w.heatCircle(10, 17, 2, 1200);
    w.step();
    expect(w.count(El.moltenGlass), greaterThan(0));
    // force cool
    for (var i = 0; i < w.el.length; i++) {
      if (w.el[i] == El.moltenGlass) w.temp[i] = 300;
    }
    w.wakeAll();
    w.step();
    expect(w.count(El.glass), greaterThan(0));
  });

  test('temperatures stay finite and clamped under heavy heating', () {
    final w = World(40, 40, seed: 9);
    w.paintCircle(20, 20, 10, El.c4);
    for (var k = 0; k < 20; k++) {
      w.heatCircle(20, 20, 15, 5000);
    }
    for (var s = 0; s < 300; s++) {
      w.step();
    }
    for (final t in w.temp) {
      expect(t.isFinite, isTrue);
      expect(t, inInclusiveRange(World.minTemp, World.maxTemp));
    }
  });
}
