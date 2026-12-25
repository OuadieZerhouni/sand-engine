import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

void main() {
  group('electricity', () {
    test('spark in the middle of a wire travels symmetrically', () {
      final w = World(41, 11, seed: 1);
      for (var x = 0; x < 41; x++) {
        w.paintCircle(x, 5, 0, El.metal);
      }
      w.paintCircle(20, 5, 0, El.spark);
      for (var k = 1; k <= 20; k++) {
        w.step();
        final l = w.life[w.index(20 - k, 5)] & 7;
        final r = w.life[w.index(20 + k, 5)] & 7;
        expect(l, 4, reason: 'left head at step $k');
        expect(r, 4, reason: 'right head at step $k');
      }
    });

    test('battery powers a lamp through a wire', () {
      final w = World(40, 10, seed: 2);
      w.paintCircle(2, 5, 0, El.battery);
      for (var x = 3; x < 30; x++) {
        w.paintCircle(x, 5, 0, El.metal);
      }
      w.paintCircle(30, 5, 0, El.lamp);
      for (var s = 0; s < 60; s++) {
        w.step();
      }
      expect(w.life[w.index(30, 5)] >> 3, greaterThan(0));
    });

    test('sparks heat conductors (igniter ignites oil)', () {
      final w = World(40, 20, seed: 3);
      w.paintCircle(2, 15, 0, El.battery);
      for (var x = 3; x < 20; x++) {
        w.paintCircle(x, 15, 0, El.metal);
      }
      w.paintCircle(20, 15, 0, El.igniter);
      w.paintCircle(20, 14, 0, El.oil);
      w.paintCircle(21, 15, 0, El.wood);
      var ignited = false;
      for (var s = 0; s < 600 && !ignited; s++) {
        w.step();
        ignited = w.drainEvents().any((e) => e.type == SimEventType.ignite);
      }
      expect(ignited, isTrue);
    });

    test('a powered wire detonates c4', () {
      final w = World(40, 20, seed: 8);
      w.paintCircle(2, 10, 0, El.battery);
      for (var x = 3; x < 20; x++) {
        w.paintCircle(x, 10, 0, El.metal);
      }
      w.paintCircle(22, 10, 2, El.c4);
      var boom = -1;
      for (var s = 0; s < 600 && boom < 0; s++) {
        w.step();
        if (w.drainEvents().any((e) => e.type == SimEventType.explosion)) {
          boom = s;
        }
      }
      expect(boom, greaterThanOrEqualTo(0));
    });

    test('lightning strikes down and energises metal', () {
      final w = World(30, 60, seed: 4);
      for (var x = 0; x < 30; x++) {
        w.paintCircle(x, 55, 0, El.metal);
      }
      w.paintCircle(15, 1, 0, El.lightning);
      var energised = false;
      for (var s = 0; s < 30 && !energised; s++) {
        w.step();
        for (var x = 0; x < 30; x++) {
          if (w.el[w.index(x, 55)] == El.metal && w.life[w.index(x, 55)] != 0) {
            energised = true;
          }
        }
      }
      expect(energised, isTrue);
    });
  });

  group('air', () {
    test('explosion raises pressure; air calms down afterwards', () {
      final w = World(64, 64, seed: 5);
      w.paintCircle(32, 32, 3, El.c4);
      w.heatCircle(32, 32, 3, 800);
      w.step();
      w.step();
      var maxP = 0.0;
      for (final p in w.pressure) {
        if (p > maxP) maxP = p;
      }
      expect(maxP, greaterThan(1));
      for (var s = 0; s < 3000; s++) {
        w.step();
      }
      for (final p in w.pressure) {
        expect(p, 0);
      }
    });

    test('an explosion flings nearby sand upward', () {
      final w = World(64, 64, seed: 9);
      for (var x = 16; x < 48; x++) {
        for (var y = 54; y < 64; y++) {
          w.paintCircle(x, y, 0, El.sand);
        }
      }
      w.paintCircle(32, 51, 2, El.c4);
      while (w.awakeChunkCount > 0) {
        w.step();
      }
      w.heatCircle(32, 51, 2, 800);
      var minY = 64;
      for (var s = 0; s < 40; s++) {
        w.step();
        for (var i = 0; i < w.el.length; i++) {
          if (w.el[i] == El.sand && i ~/ 64 < minY) minY = i ~/ 64;
        }
      }
      expect(minY, lessThan(50)); // sand rose above the pile top (54)
    });

    test('wind pushes light powder sideways', () {
      final w = World(64, 32, seed: 6);
      for (var x = 10; x < 20; x++) {
        for (var y = 28; y < 32; y++) {
          w.paintCircle(x, y, 0, El.ash);
        }
      }
      double meanX() {
        var s = 0, n = 0;
        for (var i = 0; i < w.el.length; i++) {
          if (w.el[i] == El.ash) {
            s += i % w.width;
            n++;
          }
        }
        return s / n;
      }

      final before = meanX();
      for (var s = 0; s < 200; s++) {
        if (s % 2 == 0) {
          for (var y = 24; y < 32; y += 4) {
            w.pushAir(12, y, 3, 0);
          }
        }
        w.step();
      }
      expect(meanX(), greaterThan(before + 2));
    });

    test('fan blows smoke upward faster', () {
      double run(bool fan) {
        final w = World(32, 64, seed: 7);
        if (fan) {
          for (var x = 12; x < 20; x++) {
            w.paintCircle(x, 63, 0, El.fan);
          }
        }
        w.paintCircle(16, 59, 2, El.smoke);
        for (var s = 0; s < 20; s++) {
          w.step();
        }
        var sum = 0, n = 0;
        for (var i = 0; i < w.el.length; i++) {
          if (w.el[i] == El.smoke) {
            sum += i ~/ w.width;
            n++;
          }
        }
        return sum / n;
      }

      expect(run(true), lessThan(run(false)));
    });
  });
}
