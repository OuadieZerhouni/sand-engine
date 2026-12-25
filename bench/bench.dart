// AOT benchmark: dart compile exe bench/bench.dart -o build/bench.exe
//
// Usage: bench.exe [--stages] [--grids] [--steps=N]
//   --stages : per-stage table (cumulative stage masks) at 192x340
//   --grids  : full engine across all grid sizes (default if no flag)
import 'dart:io';
import 'dart:typed_data';

import 'package:sand_engine/sand_engine.dart';

const grids = [
  [128, 228],
  [160, 284],
  [192, 340],
  [256, 455],
];

const stageMasks = <String, int>{
  'S1 movement': Stage.movement,
  'S1+S2 heat': Stage.movement | Stage.heat,
  'S1-S3 react': Stage.movement | Stage.heat | Stage.reactions,
  'S1-S4 air': Stage.movement | Stage.heat | Stage.reactions | Stage.air,
  'S1-S5 elec': Stage.all,
};

int measured = 300;

void main(List<String> args) {
  for (final a in args) {
    if (a.startsWith('--steps=')) measured = int.parse(a.substring(8));
  }
  final doStages = args.contains('--stages');
  final doGrids = args.contains('--grids') || !doStages;
  stdout.writeln('Dart ${Platform.version.split(' ').first}, '
      '${Platform.numberOfProcessors} logical CPUs, measured steps=$measured');
  if (doStages) {
    stdout.writeln('\n### Per-stage (192x340)\n');
    _header();
    for (final e in stageMasks.entries) {
      for (final s in Scene.values) {
        _row(e.key, 192, 340, s, e.value);
      }
    }
  }
  if (doGrids) {
    stdout.writeln('\n### Full engine (all stages)\n');
    _header();
    for (final g in grids) {
      for (final s in Scene.values) {
        _row('all', g[0], g[1], s, Stage.all);
      }
    }
  }
}

void _header() {
  stdout.writeln('| stages | grid | scene | sim med | sim p95 | render med | '
      'render p95 | total med | total p95 | awake chunks (avg) |');
  stdout.writeln('|---|---|---|---|---|---|---|---|---|---|');
}

void _row(String label, int w, int h, Scene scene, int mask) {
  final r = runScene(w, h, scene, mask);
  String f(double v) => v.toStringAsFixed(2);
  stdout.writeln('| $label | ${w}x$h | ${scene.label} | ${f(r.simMed)} | '
      '${f(r.simP95)} | ${f(r.renMed)} | ${f(r.renP95)} | ${f(r.totMed)} | '
      '${f(r.totP95)} | ${r.awake.toStringAsFixed(0)}/${r.chunks} |');
}

enum Scene {
  a('a mix60'),
  b('b settled'),
  c('c chaos');

  const Scene(this.label);
  final String label;
}

class Result {
  Result(this.sim, this.ren, this.awake, this.chunks);
  final List<double> sim, ren;
  final double awake;
  final int chunks;
  late final List<double> tot = [
    for (var i = 0; i < sim.length; i++) sim[i] + ren[i]
  ];
  double get simMed => pct(sim, 0.5);
  double get simP95 => pct(sim, 0.95);
  double get renMed => pct(ren, 0.5);
  double get renP95 => pct(ren, 0.95);
  double get totMed => pct(tot, 0.5);
  double get totP95 => pct(tot, 0.95);
}

double pct(List<double> v, double p) {
  final s = List<double>.of(v)..sort();
  return s[((s.length - 1) * p).round()];
}

const activeRoster = [
  El.sand, El.water, El.stone, El.wood, El.fire, El.smoke, El.steam, El.ice,
  El.snow, El.lava, El.oil, El.gunpowder, El.acid, El.salt, El.saltwater,
  El.plant, El.metal, El.glass, El.battery, El.gas, El.nitro, El.ash,
  El.ember, El.heater, El.cooler, El.mercury, El.mud, El.coal, El.lamp,
  El.seed, El.wax, El.fan,
];

Result runScene(int w, int h, Scene scene, int mask) {
  final world = World(w, h, seed: 1234, stages: mask);
  final r = Rng(99);
  int warm;
  switch (scene) {
    case Scene.a:
      final target = (w * h * 0.6).round();
      var filled = 0;
      var k = 0;
      while (filled < target) {
        final e = activeRoster[r.below(activeRoster.length)];
        final x = r.below(w), y = r.below(h), rad = 2 + r.below(4);
        world.paintCircle(x, y, rad, e);
        if (++k % 32 == 0) filled = w * h - world.count(El.empty);
      }
      warm = 30;
    case Scene.b:
      // Layered settled landscape.
      final floor = h - (h * 0.08).round();
      for (var y = floor; y < h; y++) {
        for (var x = 0; x < w; x += 3) {
          world.paintCircle(x, y, 2, El.stone);
        }
      }
      for (var k = 0; k < 6; k++) {
        world.paintCircle(r.below(w), floor - 20 - r.below(h ~/ 4), 12,
            [El.sand, El.salt, El.coal, El.snow][k % 4]);
      }
      for (var y = (h * 0.45).round(); y < floor; y++) {
        for (var x = 0; x < w; x++) {
          if (world.el[y * w + x] != 0) continue;
          final band = (y * 7) ~/ h;
          world.paintCircle(
              x, y, 0, [El.sand, El.water, El.oil, El.sand, El.water, El.mud, El.sand][band]);
        }
      }
      for (var k = 0; k < 4; k++) {
        final x = r.below(w - 20), y = (h * 0.3).round() + r.below(h ~/ 6);
        for (var dx = 0; dx < 20; dx++) {
          world.paintCircle(x + dx, y, 0, k.isEven ? El.wood : El.metal);
        }
      }
      warm = 1500;
    case Scene.c:
      _chaosBase(world, r);
      warm = 60;
  }
  for (var i = 0; i < warm; i++) {
    if (scene == Scene.c) _chaosInject(world, r, i);
    world.step();
    world.drainEvents();
  }
  final rgba = Uint32List(w * h);
  final glow = Uint32List(((w + 3) ~/ 4) * ((h + 3) ~/ 4));
  final sim = <double>[], ren = <double>[];
  var awakeSum = 0;
  final sw = Stopwatch();
  for (var i = 0; i < measured; i++) {
    if (scene == Scene.c) _chaosInject(world, r, warm + i);
    awakeSum += world.awakeChunkCount;
    sw
      ..reset()
      ..start();
    world.step();
    sw.stop();
    sim.add(sw.elapsedMicroseconds / 1000.0);
    sw
      ..reset()
      ..start();
    world.render(rgba);
    world.renderGlow(glow, 4);
    sw.stop();
    ren.add(sw.elapsedMicroseconds / 1000.0);
    world.drainEvents();
  }
  return Result(sim, ren, awakeSum / measured, world.chunksX * world.chunksY);
}

void _chaosBase(World world, Rng r) {
  final w = world.width, h = world.height;
  // water pool bottom 20%
  for (var y = (h * 0.8).round(); y < h; y++) {
    for (var x = 0; x < w; x++) {
      world.paintCircle(x, y, 0, El.water);
    }
  }
  // wooden platforms, oil, gunpowder, metal wire + battery + lamp, fans
  for (var k = 0; k < 5; k++) {
    final x = r.below(w - 30), y = (h * 0.35).round() + r.below(h ~/ 3);
    for (var dx = 0; dx < 30; dx++) {
      world.paintCircle(x + dx, y, 1, El.wood);
    }
    world.paintCircle(x + 15, y - 6, 5, k.isEven ? El.gunpowder : El.oil);
  }
  final wy = (h * 0.25).round();
  for (var x = 4; x < w - 4; x++) {
    world.paintCircle(x, wy, 0, El.metal);
  }
  world.paintCircle(3, wy, 1, El.battery);
  world.paintCircle(w - 4, wy - 1, 1, El.lamp, replace: true);
  for (var x = w ~/ 3; x < w ~/ 3 + 8; x++) {
    world.paintCircle(x, (h * 0.78).round(), 0, El.fan, replace: true);
  }
  world.paintCircle(w ~/ 2, (h * 0.6).round(), 8, El.lava);
}

void _chaosInject(World world, Rng r, int i) {
  final w = world.width, h = world.height;
  if (i % 6 == 0) {
    const inject = [El.fire, El.water, El.lava, El.gunpowder, El.oil, El.sand];
    world.paintCircle(r.below(w), r.below(h ~/ 2), 3 + r.below(3),
        inject[r.below(inject.length)]);
  }
  if (i % 30 == 0) {
    final x = r.below(w), y = h ~/ 4 + r.below(h ~/ 2);
    world.paintCircle(x, y, 3, El.c4, replace: true);
    world.heatCircle(x, y, 3, 800);
  }
  if (i % 10 == 0) {
    world.pushAir(r.below(w), r.below(h), (r.nextDouble() - 0.5) * 8,
        (r.nextDouble() - 0.5) * 8);
  }
}
