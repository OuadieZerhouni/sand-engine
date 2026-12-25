import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

/// Pre-launch fixes: a fire brush lights what it touches (`kindle`), and the
/// app can re-arm the one-time reaction events (`rearmReactions`).
void main() {
  World plank(int seed) {
    final w = World(60, 60, seed: seed);
    for (var x = 10; x < 50; x++) {
      for (var y = 30; y < 34; y++) {
        w.paintCircle(x, y, 0, El.wood);
      }
    }
    return w;
  }

  test('a one-cell fire tap on a plank sets it burning within a second', () {
    for (final seed in [1, 2, 3, 4, 5]) {
      final w = plank(seed);
      // The tap lands just above the plank (the flame itself rises away).
      w.paintCircle(30, 29, 1, El.fire);
      expect(w.kindle(30, 29, 1), greaterThan(0), reason: 'the ring touches the plank');
      var burning = 0;
      for (var s = 0; s < 60; s++) {
        w.step();
      }
      burning = w.count(El.ember);
      expect(burning, greaterThan(0), reason: 'seed $seed: nothing caught');
    }
  });

  test('kindle only heats flammable cells and never cools hot ones', () {
    final w = World(20, 20, seed: 1);
    w.paintCircle(5, 5, 0, El.stone);
    w.paintCircle(6, 5, 0, El.wood);
    w.paintCircle(7, 5, 0, El.wood);
    w.temp[w.index(7, 5)] = 900;
    w.kindle(6, 5, 1);
    expect(w.temp[w.index(5, 5)], World.ambient);
    expect(w.temp[w.index(6, 5)], greaterThan(280));
    expect(w.temp[w.index(7, 5)], 900);
  });

  test('rearmReactions lets a pair fire its first-time event again', () {
    List<String> run(World w) {
      final keys = <String>[];
      for (var s = 0; s < 40; s++) {
        w.step();
        for (final e in w.drainEvents()) {
          if (e.type == SimEventType.reactionFirst) keys.add(e.pairKey!);
        }
      }
      return keys;
    }

    final w = World(32, 40, seed: 1);
    w.paintCircle(16, 10, 3, El.lava, replace: true);
    w.paintCircle(16, 16, 3, El.water, replace: true);
    final first = run(w);
    expect(first, isNotEmpty);
    w.paintCircle(8, 24, 3, El.lava, replace: true);
    w.paintCircle(8, 30, 3, El.water, replace: true);
    expect(run(w).toSet().intersection(first.toSet()), isEmpty, reason: 'already seen in this world');
    w.rearmReactions();
    w.paintCircle(24, 24, 3, El.lava, replace: true);
    w.paintCircle(24, 30, 3, El.water, replace: true);
    expect(run(w), isNotEmpty);
  });
}
