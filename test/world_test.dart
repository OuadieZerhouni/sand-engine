import 'dart:typed_data';

import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

/// A scripted busy scene touching every stage.
World chaos(int seed, {int w = 96, int h = 120}) {
  final world = World(w, h, seed: seed);
  final r = Rng(seed * 31 + 1);
  for (var y = h - 20; y < h; y++) {
    for (var x = 0; x < w; x++) {
      world.paintCircle(x, y, 0, El.water);
    }
  }
  for (var x = 4; x < w - 4; x++) {
    world.paintCircle(x, 30, 0, El.metal);
  }
  world.paintCircle(3, 30, 1, El.battery);
  world.paintCircle(w - 4, 29, 1, El.lamp, replace: true);
  world.paintCircle(w ~/ 2, 60, 6, El.lava);
  world.paintCircle(20, 80, 5, El.gunpowder);
  world.paintCircle(70, 80, 5, El.wood);
  world.paintCircle(40, 95, 2, El.fan, replace: true);
  for (var k = 0; k < 20; k++) {
    world.paintCircle(r.below(w), r.below(h ~/ 2), 3,
        [El.sand, El.oil, El.fire, El.acid, El.salt, El.seed][k % 6]);
  }
  return world;
}

void runChaos(World world, int steps, int seed) {
  final r = Rng(seed);
  for (var s = 0; s < steps; s++) {
    if (s % 50 == 0) {
      world.paintCircle(r.below(world.width), 40 + r.below(40), 3, El.c4,
          replace: true);
    }
    if (s % 50 == 1) world.heatCircle(r.below(world.width), 60, 4, 900);
    if (s % 40 == 0) world.pushAir(r.below(world.width), 50, 4, -2);
    if (s % 120 == 0) world.paintCircle(r.below(world.width), 2, 0, El.lightning);
    world.step();
    world.drainEvents();
  }
}

void main() {
  test('determinism: same seed + same paints -> identical hash at 1000', () {
    final a = chaos(5), b = chaos(5);
    runChaos(a, 1000, 77);
    runChaos(b, 1000, 77);
    expect(a.stateHash(), b.stateHash());
    final c = chaos(6);
    runChaos(c, 1000, 77);
    expect(c.stateHash(), isNot(a.stateHash()));
  });

  test('no NaN/inf temps, ids valid, after 1500 chaotic steps', () {
    final w = chaos(9);
    runChaos(w, 1500, 3);
    for (var i = 0; i < w.el.length; i++) {
      expect(w.temp[i].isFinite, isTrue);
      expect(w.temp[i], inInclusiveRange(World.minTemp, World.maxTemp));
      expect(w.el[i], lessThan(El.count));
    }
    for (final p in w.pressure) {
      expect(p.isFinite, isTrue);
    }
  });

  group('chunk sleep', () {
    test('settled world sleeps', () {
      final w = World(64, 64, seed: 1);
      w.paintCircle(32, 20, 8, El.sand);
      w.paintCircle(10, 20, 5, El.water);
      var s = 0;
      while (w.awakeChunkCount > 0 && s < 3000) {
        w.step();
        s++;
      }
      expect(w.awakeChunkCount, 0, reason: 'never slept');
    });

    test('painting next to a sleeping chunk wakes it', () {
      final w = World(64, 64, seed: 1);
      w.paintCircle(32, 56, 6, El.sand);
      while (w.awakeChunkCount > 0) {
        w.step();
      }
      final sandBefore = w.count(El.sand);
      // paint in the (sleeping) chunk above the pile
      w.paintCircle(32, 20, 2, El.sand);
      for (var s = 0; s < 200; s++) {
        w.step();
      }
      expect(w.count(El.sand), greaterThan(sandBefore));
      // nothing remains near where it was painted
      for (var y = 16; y < 25; y++) {
        expect(w.el[w.index(32, y)], El.empty, reason: 'y=$y');
      }
    });

    test('removing support across a chunk border wakes the chunk above', () {
      final w = World(32, 48, seed: 2);
      for (var x = 0; x < 32; x++) {
        w.paintCircle(x, 16, 0, El.wall); // first row of chunk row 1
      }
      for (var y = 10; y < 16; y++) {
        for (var x = 4; x < 12; x++) {
          w.paintCircle(x, y, 0, El.sand);
        }
      }
      while (w.awakeChunkCount > 0) {
        w.step();
      }
      expect(w.isChunkAwake(0, 0), isFalse);
      w.erase(8, 16, 0);
      for (var s = 0; s < 100; s++) {
        w.step();
      }
      var below = 0;
      for (var i = 17 * 32; i < w.el.length; i++) {
        if (w.el[i] == El.sand) below++;
      }
      expect(below, greaterThan(0));
    });

    // A metal bar crosses one chunk border; everything sleeps; a heater is
    // placed at one end. Heat must cross into the sleeping chunk (exercising
    // each of the four border branches of the heat pass) and wake it.
    final dirs = {
      'right': [10, 8, 22, 8, 1, 0], // heater left end, far end in chunk +x
      'left': [22, 8, 10, 8, -1, 0],
      'down': [8, 10, 8, 22, 0, 1],
      'up': [8, 22, 8, 10, 0, -1],
    };
    for (final d in dirs.entries) {
      test('heat crosses a chunk border into a sleeping chunk (${d.key})', () {
        final v = d.value;
        final w = World(32, 32, seed: 3);
        final hx = v[0], hy = v[1], fx = v[2], fy = v[3];
        for (var k = 0; k <= 12; k++) {
          w.paintCircle(hx + v[4] * k, hy + v[5] * k, 0, El.metal);
        }
        while (w.awakeChunkCount > 0) {
          w.step();
        }
        expect(w.isChunkAwake(fx >> 4, fy >> 4), isFalse);
        w.paintCircle(hx, hy, 0, El.heater, replace: true);
        var woke = false;
        for (var s = 0; s < 3000; s++) {
          w.step();
          if (w.isChunkAwake(fx >> 4, fy >> 4)) woke = true;
        }
        expect(woke, isTrue);
        expect(w.temp[w.index(fx, fy)], greaterThan(World.ambient + 5));
      });
    }

    test('snow and ice survive several seconds at room temperature', () {
      final w = World(40, 40, seed: 4);
      w.paintCircle(10, 36, 3, El.snow);
      for (var x = 25; x < 35; x++) {
        for (var y = 34; y < 40; y++) {
          w.paintCircle(x, y, 0, El.ice);
        }
      }
      final snow0 = w.count(El.snow), ice0 = w.count(El.ice);
      for (var s = 0; s < 300; s++) {
        w.step(); // 5 s at 60 Hz
      }
      expect(w.count(El.snow), greaterThan(snow0 * 0.9));
      expect(w.count(El.ice), greaterThan(ice0 * 0.9));
    });
  });

  group('codec', () {
    test('round trip', () {
      final w = chaos(4);
      runChaos(w, 200, 9);
      final bytes = w.encode();
      final d = World.decode(bytes);
      expect(d.width, w.width);
      expect(d.height, w.height);
      expect(d.stepCount, w.stepCount);
      expect(d.rng.state, w.rng.state);
      expect(d.el, w.el);
      expect(d.life, w.life);
      for (var i = 0; i < w.el.length; i++) {
        expect((d.temp[i] - w.temp[i]).abs(), lessThanOrEqualTo(0.2501));
      }
      // RLE keeps even a busy world well under the raw 7 bytes/cell
      expect(bytes.length, lessThan(w.el.length * 3));
      // and a settled/empty world is tiny
      expect(World(192, 340).encode().length, lessThan(64));
    });

    test('decoded worlds continue deterministically', () {
      final w = chaos(4);
      runChaos(w, 100, 9);
      final bytes = w.encode();
      final a = World.decode(bytes), b = World.decode(bytes);
      runChaos(a, 300, 1);
      runChaos(b, 300, 1);
      expect(a.stateHash(), b.stateHash());
    });

    test('rejects garbage and unknown versions', () {
      expect(() => World.decode(Uint8List.fromList([1, 2, 3])),
          throwsFormatException);
      final bytes = World(8, 8).encode();
      final bad = Uint8List.fromList(bytes)..[4] = 99;
      expect(() => World.decode(bad), throwsFormatException);
      final trunc = Uint8List.sublistView(bytes, 0, bytes.length - 2);
      expect(() => World.decode(trunc), throwsFormatException);
    });
  });

  group('render', () {
    test('fills buffer; fire and lava glow, empty is background', () {
      final w = World(32, 32, seed: 1);
      w.paintCircle(8, 8, 2, El.fire);
      w.paintCircle(24, 24, 3, El.lava);
      final out = Uint32List(32 * 32);
      w.render(out);
      final bg = argbToRgbaWord(Elements.all[0].color);
      expect(out[w.index(0, 0)], bg);
      expect(out[w.index(24, 24)], isNot(bg));
      final glow = Uint32List(8 * 8);
      w.renderGlow(glow, 4);
      expect(glow[6 * 8 + 6] & 0xFF, greaterThan(40)); // red channel at lava
      expect(glow[0] & 0xFFFFFF, 0); // nothing emits in the corner
    });

    test('hot metal glows', () {
      final w = World(8, 8, seed: 1);
      w.paintCircle(4, 4, 1, El.metal);
      final out = Uint32List(64);
      w.render(out);
      final cold = out[w.index(4, 4)];
      w.temp[w.index(4, 4)] = 1400;
      w.render(out);
      expect(out[w.index(4, 4)] & 0xFF, greaterThan(cold & 0xFF));
    });
  });
}
