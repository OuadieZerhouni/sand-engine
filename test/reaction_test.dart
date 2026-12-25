import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

void main() {
  group('reaction table (one test per reaction)', () {
    for (final r in Reactions.table) {
      test(r.pairKey, () {
        // Wall-boxed pair so nothing can wander off; heat disabled so
        // phase changes do not race the reaction.
        final w = World(12, 12,
            seed: 21, stages: Stage.movement | Stage.reactions);
        for (var i = 0; i < w.el.length; i++) {
          w.el[i] = El.wall;
        }
        final ia = w.index(5, 5), ib = w.index(6, 5);
        w.el[ia] = r.a;
        w.el[ib] = r.b;
        w.life[ia] = Elements.all[r.a].lifeMax;
        w.life[ib] = Elements.all[r.b].lifeMax;
        w.temp[ia] = Elements.all[r.a].defaultTemp;
        w.temp[ib] = Elements.all[r.b].defaultTemp;
        w.wakeAll();
        var fired = false;
        for (var s = 0; s < 60000 && !fired; s++) {
          w.step();
          fired = w.drainEvents().any((e) =>
              e.type == SimEventType.reactionFirst && e.pairKey == r.pairKey);
        }
        expect(fired, isTrue, reason: 'reaction never fired');
        if (r.resultA != Reaction.keep) {
          expect(w.el[ia], r.resultA);
        } else if (r.spendA) {
          expect(w.el[ia], anyOf(r.a, El.empty));
        } else {
          expect(w.el[ia], r.a);
        }
        expect(w.el[ib], r.resultB == Reaction.keep ? r.b : r.resultB);
      });
    }
  });

  test('reactionFirst fires once per pair', () {
    final w = World(20, 20, seed: 5);
    w.paintCircle(10, 15, 5, El.water);
    w.paintCircle(10, 8, 3, El.salt);
    final keys = <String>[];
    for (var s = 0; s < 600; s++) {
      w.step();
      for (final e in w.drainEvents()) {
        if (e.type == SimEventType.reactionFirst) keys.add(e.pairKey!);
      }
    }
    expect(keys.where((k) => k == 'salt+water').length, 1);
  });

  test('slow reaction runs in a still, settled world (rust)', () {
    final w = World(48, 48, seed: 8);
    for (var x = 10; x < 38; x++) {
      for (var y = 36; y < 40; y++) {
        w.paintCircle(x, y, 0, El.metal);
      }
    }
    for (var y = 20; y < 48; y++) {
      for (var x = 0; x < 48; x++) {
        w.paintCircle(x, y, 0, El.water);
      }
    }
    var rusted = false;
    for (var s = 0; s < 6000 && !rusted; s++) {
      w.step();
      rusted = w.count(El.rust) > 0;
    }
    expect(rusted, isTrue);
  });

  test('fire burns wood to embers and ash, emits smoke', () {
    final w = World(40, 40, seed: 12);
    for (var x = 5; x < 35; x++) {
      for (var y = 30; y < 34; y++) {
        w.paintCircle(x, y, 0, El.wood);
      }
    }
    w.paintCircle(20, 28, 2, El.fire);
    var sawSmoke = false, sawEmber = false;
    for (var s = 0; s < 3000; s++) {
      w.step();
      if (w.count(El.smoke) > 0) sawSmoke = true;
      if (w.count(El.ember) > 0) sawEmber = true;
    }
    expect(sawSmoke, isTrue);
    expect(sawEmber, isTrue);
    expect(w.count(El.wood), lessThan(120));
    expect(w.count(El.ash), greaterThan(0));
  });

  test('gunpowder chain-explodes and emits explosion events', () {
    final w = World(60, 40, seed: 13);
    w.paintCircle(30, 34, 5, El.gunpowder);
    w.heatCircle(30, 30, 1, 400);
    w.paintCircle(30, 30, 0, El.fire);
    var explosions = 0;
    for (var s = 0; s < 400; s++) {
      w.step();
      explosions +=
          w.drainEvents().where((e) => e.type == SimEventType.explosion).length;
    }
    expect(explosions, greaterThan(3));
    expect(w.count(El.gunpowder), lessThan(10));
  });

  test('seed sprouts on wet sand and grows a stalk', () {
    final w = World(30, 40, seed: 14);
    for (var x = 0; x < 30; x++) {
      for (var y = 34; y < 40; y++) {
        w.paintCircle(x, y, 0, El.sand);
      }
    }
    w.paintCircle(15, 30, 0, El.seed);
    for (var s = 0; s < 50; s++) {
      w.step();
    }
    w.paintCircle(12, 30, 1, El.water);
    for (var s = 0; s < 600; s++) {
      w.step();
    }
    expect(w.count(El.plant), greaterThan(4));
  });

  test('clone copies the first toucher; void deletes', () {
    final w = World(30, 30, seed: 15);
    w.paintCircle(10, 25, 0, El.clone);
    w.paintCircle(10, 24, 0, El.sand);
    w.paintCircle(22, 28, 1, El.voidEl);
    for (var s = 0; s < 300; s++) {
      w.step();
    }
    expect(w.count(El.sand), greaterThan(5));
  });

  test('void floor swallows everything that lands on it', () {
    final w = World(30, 30, seed: 16);
    for (var x = 0; x < 30; x++) {
      w.paintCircle(x, 29, 0, El.voidEl);
    }
    w.paintCircle(15, 10, 4, El.sand);
    w.paintCircle(8, 10, 3, El.water);
    for (var s = 0; s < 600; s++) {
      w.step();
    }
    expect(w.count(El.sand), 0);
    expect(w.count(El.water), 0);
    expect(w.count(El.voidEl), 30);
  });
}
