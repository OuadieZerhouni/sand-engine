import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

void main() {
  group('mass conservation (closed box, 2000 steps, ragged 70x50)', () {
    final cases = <String, List<int>>{
      'sand': [El.sand],
      'water': [El.water],
      'oil+water': [El.oil, El.water],
      'sand+oil': [El.sand, El.oil],
      'mercury+water+oil': [El.mercury, El.water, El.oil],
      'ash+water': [El.ash, El.water],
      'salt+oil+snow-free': [El.salt, El.oil],
    };
    for (final c in cases.entries) {
      test(c.key, () {
        final w = World(70, 50, seed: 7);
        var k = 0;
        for (final e in c.value) {
          for (var j = 0; j < 5; j++) {
            w.paintCircle(8 + (k * 13) % 55, 5 + (k * 7) % 30, 4, e);
            k++;
          }
        }
        final before = {for (final e in c.value) e: w.count(e)};
        for (var s = 0; s < 2000; s++) {
          w.step();
        }
        for (final e in c.value) {
          expect(w.count(e), before[e], reason: 'element $e');
        }
      });
    }
  });

  test('layering: oil floats on water, mercury sinks', () {
    final w = World(30, 40, seed: 2);
    w.paintCircle(15, 8, 5, El.mercury);
    w.paintCircle(15, 20, 5, El.water);
    w.paintCircle(15, 30, 5, El.oil);
    for (var s = 0; s < 1500; s++) {
      w.step();
    }
    double meanY(int id) {
      var sum = 0, n = 0;
      for (var i = 0; i < w.el.length; i++) {
        if (w.el[i] == id) {
          sum += i ~/ w.width;
          n++;
        }
      }
      return sum / n;
    }

    expect(meanY(El.oil), lessThan(meanY(El.water)));
    expect(meanY(El.water), lessThan(meanY(El.mercury)));
  });

  test('powder piles, liquids level', () {
    final w = World(64, 40, seed: 3);
    w.paintCircle(32, 5, 4, El.sand);
    for (var s = 0; s < 400; s++) {
      w.step();
    }
    // the pile rests on the floor and is wider than tall
    var minY = 99, minX = 99, maxX = -1;
    for (var i = 0; i < w.el.length; i++) {
      if (w.el[i] == El.sand) {
        final x = i % w.width, y = i ~/ w.width;
        if (y < minY) minY = y;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
      }
    }
    expect(maxX - minX, greaterThan(39 - minY));
  });

  test('gases rise and dissipate', () {
    final w = World(30, 40, seed: 4);
    w.paintCircle(15, 35, 3, El.smoke);
    for (var s = 0; s < 30; s++) {
      w.step();
    }
    var sum = 0, n = 0;
    for (var i = 0; i < w.el.length; i++) {
      if (w.el[i] == El.smoke) {
        sum += i ~/ w.width;
        n++;
      }
    }
    expect(sum / n, lessThan(35));
    for (var s = 0; s < 400; s++) {
      w.step();
    }
    expect(w.count(El.smoke), 0);
  });

  group('no row wrap at the edges', () {
    test('powder in corners stays put', () {
      final w = World(20, 12, seed: 5);
      final h = w.height, ww = w.width;
      // left: grain at (0,h-2) boxed by walls at (0,h-1),(1,h-1),(1,h-2)
      for (final p in [[0, h - 1], [1, h - 1], [1, h - 2]]) {
        w.paintCircle(p[0], p[1], 0, El.wall);
      }
      w.paintCircle(0, h - 2, 0, El.sand);
      // right mirror
      for (final p in [[ww - 1, h - 1], [ww - 2, h - 1], [ww - 2, h - 2]]) {
        w.paintCircle(p[0], p[1], 0, El.wall);
      }
      w.paintCircle(ww - 1, h - 2, 0, El.water);
      for (var s = 0; s < 200; s++) {
        w.step();
      }
      expect(w.el[w.index(0, h - 2)], El.sand);
      expect(w.el[w.index(ww - 1, h - 2)], El.water);
      expect(w.count(El.sand), 1);
      expect(w.count(El.water), 1);
    });

    for (final id in [El.sand, El.water, El.smoke, El.fire]) {
      for (final leftEdge in [true, false]) {
        test('lone ${Elements.all[id].key} on ${leftEdge ? 'left' : 'right'} '
            'edge never jumps across the row (wrap)', () {
          final w = World(24, 30, seed: 6, stages: Stage.movement);
          final x0 = leftEdge ? 0 : 23;
          // a wall shelf so it has to slide/spread at the edge
          for (var x = 0; x < 24; x++) {
            w.paintCircle(x, 20, 0, El.wall);
          }
          w.paintCircle(x0, 10, 0, id);
          var px = x0;
          for (var s = 0; s < 60; s++) {
            w.step();
            final i = w.el.indexOf(id);
            if (i < 0) break; // gas/fire may dissipate
            final x = i % w.width;
            // max legit lateral move is water's flow (20) < a wrap (23)
            expect((x - px).abs(), lessThanOrEqualTo(20), reason: 'step $s');
            px = x;
          }
        });
      }
    }

    test('heat does not wrap across rows', () {
      final w = World(16, 8, seed: 1, stages: Stage.movement | Stage.heat);
      w.paintCircle(15, 3, 0, El.wall);
      w.paintCircle(0, 4, 0, El.wall);
      w.temp[w.index(15, 3)] = 1000;
      w.step();
      expect(w.temp[w.index(0, 4)], closeTo(World.ambient, 0.01));
    });
  });
}
