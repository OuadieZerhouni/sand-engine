import 'package:sand_engine/sand_engine.dart';
import 'package:test/test.dart';

/// Burning structures cave in (world_struct.dart): wood left hanging when
/// fire eats its support crumbles to embers; never-supported wood and other
/// solids stay static.
void main() {
  /// A wooden table: two legs on a stone floor and a top across them.
  World table({int seed = 1}) {
    final w = World(60, 50, seed: seed);
    for (var x = 0; x < 60; x++) {
      w.paintCircle(x, 49, 0, El.stone);
    }
    for (var y = 30; y < 49; y++) {
      w.paintCircle(15, y, 0, El.wood);
      w.paintCircle(45, y, 0, El.wood);
    }
    for (var x = 10; x <= 50; x++) {
      w.paintCircle(x, 29, 0, El.wood);
      w.paintCircle(x, 28, 0, El.wood);
    }
    return w;
  }

  void burnLegBases(World w) {
    // Burn through both legs near the floor: wood there turns to ember.
    for (final x in [15, 45]) {
      for (var y = 44; y < 49; y++) {
        w.temp[w.index(x, y)] = 400;
      }
    }
    w.wakeAll();
  }

  test('a table whose legs burn through caves in instead of floating', () {
    final w = table();
    final top = w.count(El.wood);
    burnLegBases(w);
    var collapsedAt = -1;
    for (var s = 0; s < 400; s++) {
      w.step();
      w.drainEvents();
      // The top row of the table is gone once it caved in.
      var row = 0;
      for (var x = 20; x <= 40; x++) {
        if (w.el[w.index(x, 28)] == El.wood) row++;
      }
      if (row == 0 && collapsedAt < 0) collapsedAt = s;
    }
    expect(collapsedAt, isNonNegative, reason: 'the table top still hangs in the air');
    expect(w.count(El.wood), lessThan(top ~/ 4));
  });

  test('wood drawn in mid-air is never "held", so fire under it does not drop it all at once', () {
    final w = World(60, 50, seed: 2);
    for (var x = 10; x <= 50; x++) {
      w.paintCircle(x, 20, 0, El.wood);
    }
    final plank = w.count(El.wood);
    // Light one end only.
    w.temp[w.index(10, 20)] = 400;
    w.wakeAll();
    for (var s = 0; s < 20; s++) {
      w.step();
      w.drainEvents();
    }
    expect(w.count(El.wood), greaterThan(plank - 10), reason: 'only the lit end burns so far');
  });

  test('glass and stone are never dropped by the rule', () {
    final w = table(seed: 3);
    for (var x = 25; x <= 35; x++) {
      w.paintCircle(x, 27, 0, El.glass);
    }
    burnLegBases(w);
    for (var s = 0; s < 400; s++) {
      w.step();
      w.drainEvents();
    }
    expect(w.count(El.glass), 11, reason: 'static solids stay static');
    expect(w.count(El.stone), 60);
  });
}
