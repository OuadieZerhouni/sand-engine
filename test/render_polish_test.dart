import 'dart:typed_data';

import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

int _r(int word) => word & 0xFF;
int _g(int word) => (word >> 8) & 0xFF;

void main() {
  test('second hue: some cells of a plant lean to the light green', () {
    final dark = elementShadeArgb(El.plant, 0x80); // low nibble 0: base hue
    final light = elementShadeArgb(El.plant, 0x8F); // low nibble 15: alt hue
    expect((light >> 8) & 0xFF, greaterThan((dark >> 8) & 0xFF));
    expect((light >> 16) & 0xFF, greaterThan((dark >> 16) & 0xFF));
    // Elements without a second hue only vary in brightness.
    expect(elementShadeArgb(El.wall, 0x80), elementShadeArgb(El.wall, 0x8F));
  });

  test('lava darkens to crust as it cools, stays bright when hot', () {
    final w = World(4, 1, seed: 1);
    for (var x = 0; x < 4; x++) {
      w.paintCircle(x, 0, 0, El.lava, replace: true);
      w.shade[x] = 0x80; // the body colour, not a skin or vein cell
    }
    w.temp[0] = 1400;
    w.temp[1] = 850;
    final out = Uint32List(4);
    w.render(out);
    expect(_r(out[0]), greaterThan(200));
    expect(_r(out[1]), lessThan(_r(out[0])));
    expect(_g(out[1]), lessThan(_g(out[0])));
  });

  test('stone shows strata: rows differ in brightness for the same shade', () {
    final w = World(8, 64, seed: 1);
    for (var y = 0; y < 64; y++) {
      for (var x = 0; x < 8; x++) {
        w.paintCircle(x, y, 0, El.stone, replace: true);
        w.shade[w.index(x, y)] = 0x80;
      }
    }
    final out = Uint32List(8 * 64);
    w.render(out);
    final reds = {for (var y = 0; y < 64; y++) _r(out[w.index(0, y)])};
    expect(reds.length, greaterThan(6));
  });

  test('a pool of lava blooms less than the same area of fire', () {
    final a = World(16, 16, seed: 1)..paintCircle(8, 8, 8, El.lava, replace: true);
    final b = World(16, 16, seed: 1)..paintCircle(8, 8, 8, El.fire, replace: true);
    final ga = Uint32List(16), gb = Uint32List(16);
    a.renderGlow(ga, 4);
    b.renderGlow(gb, 4);
    expect(_r(ga[5]), lessThan(_r(gb[5])));
    expect(_r(ga[5]), greaterThan(20));
  });

  test('rockets queued in a tube climb out instead of bursting on the ground', () {
    final w = World(9, 80, seed: 3);
    for (var y = 70; y < 79; y++) {
      w.paintCircle(4, y, 0, El.rocket, replace: true);
      w.life[w.index(4, y)] = 30;
    }
    var lowBurst = 0;
    for (var s = 0; s < 6; s++) {
      w.step();
      for (var y = 60; y < 80; y++) {
        for (var x = 0; x < 9; x++) {
          if (w.el[w.index(x, y)] == El.glitter) lowBurst++;
        }
      }
    }
    expect(lowBurst, 0);
  });

  test('a hot energised conductor still blooms (idle igniter past 450 C)', () {
    final w = World(4, 4, seed: 1);
    w.paintCircle(1, 1, 0, El.igniter, replace: true);
    final i = w.index(1, 1);
    w.temp[i] = 700;
    w.life[i] = 8; // energised, between pulses: (life & 7) < 3
    final glow = Uint32List(1);
    w.renderGlow(glow, 4);
    expect(_r(glow[0]), greaterThan(0));
  });
}
