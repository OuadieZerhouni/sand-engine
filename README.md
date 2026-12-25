# sand_engine

A falling-sand physics engine in pure Dart. Pour sand, water, lava, acid or fire into a grid and 48 elements flow, burn, melt, freeze, conduct electricity and explode, with real heat and air pressure.

It is the core of Dustlet, an iPhone sandbox game, and has no Flutter imports, so it also runs on the command line.

| Scripted scene | Every element |
|---|---|
| ![A scene simulated by the engine](docs/snap_showcase.png) | ![Samples of the elements](docs/snap_elements.png) |

## What it simulates

- **Movement:** powders pile up, liquids level out, gases rise, all driven by density
- **Heat:** conduction between cells, plus melting, freezing, boiling and condensing
- **Reactions:** burning, rusting, dissolving, plant growth and chain explosions
- **Air:** a coarse pressure and wind grid that pushes light material around
- **Electricity:** sparks, batteries, lamps and lightning

## Example

```dart
import 'dart:typed_data';
import 'package:sand_engine/sand_engine.dart';

void main() {
  final world = World(192, 340, seed: 42);
  world.paintCircle(96, 40, 12, El.sand);
  world.paintCircle(96, 200, 20, El.water);

  for (var i = 0; i < 600; i++) {
    world.step(); // one fixed 60 Hz step
    world.drainEvents(); // sounds and effects can react to these
  }

  final pixels = Uint32List(192 * 340);
  world.render(pixels); // RGBA, ready to draw
}
```

## Speed

Sleeping 16×16 chunks are skipped, so a settled scene costs almost nothing. Median time per frame, simulation plus rendering, on a 192×340 grid:

| Scene | Time |
|---|---|
| Everything moving | 4.6 ms |
| Settled | 0.75 ms |

Compiled Dart on a Mac. A 60 fps frame allows 16.7 ms.

## Run it

```bash
dart pub get
dart test                                        # 159 tests
dart run tool/snapshot.dart                      # writes the pictures above to build/
dart compile exe bench/bench.dart -o bench.exe   # then run ./bench.exe
```

How it works inside: [NOTES.md](NOTES.md).

## License

No open-source license is granted: © Ouadie Zerhouni, all rights reserved. You're welcome to read and learn from it; ask before reusing anything.
