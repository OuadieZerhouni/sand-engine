import 'dart:typed_data';

import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

/// Elements, reactions and views appended for the Dustlet app.
void main() {
  test('the discovery book has at least 48 reactions', () {
    expect(Reactions.table.length, greaterThanOrEqualTo(48));
    final keys = Reactions.table.map((r) => r.pairKey).toSet();
    expect(keys.length, Reactions.table.length, reason: 'pair keys unique');
  });

  test('fire lights a firework: it climbs, bursts into glitter, booms', () {
    final w = World(40, 90, seed: 4);
    for (var x = 0; x < 40; x++) {
      w.paintCircle(x, 89, 0, El.wall);
    }
    w.paintCircle(20, 88, 0, El.firework);
    w.paintCircle(21, 88, 0, El.fire);
    var rocket = false, glitter = false, boom = false, maxRise = 0;
    for (var s = 0; s < 400; s++) {
      w.paintCircle(21, 88, 0, El.fire);
      w.step();
      for (final e in w.drainEvents()) {
        if (e.type == SimEventType.explosion && e.power == 2) boom = true;
      }
      for (var y = 0; y < 90; y++) {
        for (var x = 0; x < 40; x++) {
          final id = w.el[w.index(x, y)];
          if (id == El.rocket) {
            rocket = true;
            if (88 - y > maxRise) maxRise = 88 - y;
          }
          if (id == El.glitter) glitter = true;
        }
      }
      if (boom && glitter) break;
    }
    expect(rocket, isTrue, reason: 'firework never became a rocket');
    expect(maxRise, greaterThan(20), reason: 'rocket should climb');
    expect(glitter, isTrue);
    expect(boom, isTrue);
  });

  test('glitter fades away', () {
    final w = World(20, 20, seed: 2);
    w.paintCircle(10, 5, 2, El.glitter);
    for (var s = 0; s < 120; s++) {
      w.step();
    }
    expect(w.count(El.glitter), 0);
  });

  test('a rocket that hits a ceiling bursts at once', () {
    final w = World(20, 20, seed: 9);
    for (var x = 0; x < 20; x++) {
      w.paintCircle(x, 10, 0, El.wall);
    }
    w.paintCircle(10, 11, 0, El.rocket);
    w.step();
    expect(w.count(El.rocket), 0);
    expect(w.count(El.glitter), greaterThan(0));
  });

  test('a cloud rains water, and snow when it is cold', () {
    final w = World(30, 30, seed: 3);
    for (var x = 5; x < 25; x++) {
      w.paintCircle(x, 3, 0, El.cloud);
    }
    for (var s = 0; s < 300; s++) {
      w.step();
    }
    expect(w.count(El.water), greaterThan(3));
    expect(w.count(El.cloud), 20, reason: 'clouds do not move or fade');

    final c = World(30, 30, seed: 3);
    for (var x = 5; x < 25; x++) {
      c.paintCircle(x, 3, 0, El.cloud);
      c.paintCircle(x, 2, 0, El.cooler);
    }
    for (var s = 0; s < 900; s++) {
      c.step();
    }
    expect(c.count(El.snow) + c.count(El.ice), greaterThan(3));
  });

  test('fire lights thermite, which runs as molten metal', () {
    final w = World(30, 30, seed: 6);
    for (var x = 0; x < 30; x++) {
      w.paintCircle(x, 29, 0, El.wall);
    }
    w.paintCircle(15, 26, 2, El.thermite);
    for (var s = 0; s < 60; s++) {
      w.step();
    }
    var top = 0;
    while (w.el[w.index(15, top)] != El.thermite) {
      top++;
    }
    var molten = false;
    for (var s = 0; s < 1500 && !molten; s++) {
      w.paintCircle(15, top - 1, 0, El.fire);
      w.step();
      molten = w.count(El.moltenMetal) > 0 || w.count(El.metal) > 0;
    }
    expect(molten, isTrue);
  });

  test('heat view: hot is warm-coloured, cold is blue', () {
    final w = World(8, 2);
    w.temp[0] = 1500;
    w.temp[1] = -60;
    final out = Uint32List(16);
    w.renderHeat(out);
    int r(int c) => c & 0xFF;
    int b(int c) => (c >> 16) & 0xFF;
    expect(r(out[0]), greaterThan(200));
    expect(b(out[1]), greaterThan(r(out[1])));
    expect(out[5] & 0xFF000000, 0xFF000000);
  });

  test('air view shows a blast as high pressure', () {
    final w = World(40, 40, seed: 1);
    final out = Uint32List(1600);
    w.renderAir(out);
    final calm = out[w.index(20, 20)] & 0xFF;
    w.paintCircle(20, 20, 1, El.c4);
    w.heatCircle(20, 20, 1, 800);
    for (var s = 0; s < 3; s++) {
      w.step();
    }
    w.renderAir(out);
    expect(out[w.index(22, 22)] & 0xFF, greaterThan(calm + 40));
  });

  test('rng state words round-trip through a save', () {
    final w = World(16, 16, seed: 77)..paintCircle(8, 8, 3, El.sand);
    for (var s = 0; s < 10; s++) {
      w.step();
    }
    final d = World.decode(w.encode());
    expect(d.rng.stateLo, w.rng.stateLo);
    expect(d.rng.stateHi, w.rng.stateHi);
    for (var s = 0; s < 50; s++) {
      w.step();
      d.step();
    }
    expect(d.stateHash(), w.stateHash());
  });
}
