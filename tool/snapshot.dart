// Dev tool: render a few scripted scenes to PNG (build/snap_*.png) so the
// look can be checked without the Flutter app. `dart run tool/snapshot.dart`
import 'dart:io';
import 'dart:typed_data';

import 'package:sand_engine/sand_engine.dart';

void main() {
  Directory('build').createSync(recursive: true);
  _scene('showcase', 192, 340, _showcase, 420);
  _scene('elements', 192, 340, _gallery, 120);
}

void _scene(String name, int w, int h, void Function(World) setup, int steps) {
  final world = World(w, h, seed: 42);
  setup(world);
  for (var s = 0; s < steps; s++) {
    world.step();
    world.drainEvents();
  }
  final rgba = Uint32List(w * h);
  world.render(rgba);
  final glow = Uint32List(((w + 3) ~/ 4) * ((h + 3) ~/ 4));
  world.renderGlow(glow, 4);
  // cheap additive bloom preview: upsample glow and add
  const scale = 2;
  final out = Uint8List(w * scale * h * scale * 4);
  final gw = (w + 3) ~/ 4;
  for (var y = 0; y < h * scale; y++) {
    for (var x = 0; x < w * scale; x++) {
      final c = rgba[(y ~/ scale) * w + (x ~/ scale)];
      final g = glow[(y ~/ (4 * scale)) * gw + (x ~/ (4 * scale))];
      final o = (y * w * scale + x) * 4;
      out[o] = ((c & 0xFF) + (g & 0xFF) * 0.35).clamp(0, 255).toInt();
      out[o + 1] = (((c >> 8) & 0xFF) + ((g >> 8) & 0xFF) * 0.35).clamp(0, 255).toInt();
      out[o + 2] = (((c >> 16) & 0xFF) + ((g >> 16) & 0xFF) * 0.35).clamp(0, 255).toInt();
      out[o + 3] = 255;
    }
  }
  File('build/snap_$name.png').writeAsBytesSync(_png(w * scale, h * scale, out));
  stdout.writeln('build/snap_$name.png  step=${world.stepCount}');
}

void _showcase(World w) {
  final W = w.width, H = w.height;
  // ground
  for (var y = H - 30; y < H; y++) {
    for (var x = 0; x < W; x++) {
      w.paintCircle(x, y, 0, y > H - 8 ? El.stone : El.sand);
    }
  }
  // pool with oil on top
  for (var y = H - 60; y < H - 30; y++) {
    for (var x = 110; x < 185; x++) {
      w.paintCircle(x, y, 0, El.water);
    }
  }
  for (var x = 105; x < 110; x++) {
    for (var y = H - 70; y < H - 30; y++) {
      w.paintCircle(x, y, 0, El.glass);
    }
  }
  w.paintCircle(150, H - 75, 6, El.oil);
  // lava blob onto the sand on the left
  w.paintCircle(40, H - 60, 9, El.lava);
  // wood log + fire
  for (var x = 60; x < 95; x++) {
    for (var y = 150; y < 155; y++) {
      w.paintCircle(x, y, 0, El.wood);
    }
  }
  w.paintCircle(75, 147, 2, El.fire);
  // metal wire + battery + lamp
  for (var x = 20; x < 170; x++) {
    w.paintCircle(x, 60, 0, El.metal);
  }
  w.paintCircle(19, 60, 1, El.battery);
  w.paintCircle(171, 60, 2, El.lamp);
  // snow, salt, acid on stone
  w.paintCircle(30, 100, 6, El.snow);
  for (var x = 120; x < 170; x++) {
    for (var y = 110; y < 116; y++) {
      w.paintCircle(x, y, 0, El.stone);
    }
  }
  w.paintCircle(145, 100, 4, El.acid);
  // gunpowder heap -> will be lit later via fire touching it
  w.paintCircle(25, 240, 6, El.gunpowder);
  w.paintCircle(25, 232, 1, El.fire);
  // plants
  w.paintCircle(100, H - 32, 0, El.seed);
  w.paintCircle(101, H - 33, 1, El.water);
  w.paintCircle(96, 20, 5, El.smoke);
  w.paintCircle(60, 20, 5, El.steam);
}

void _gallery(World w) {
  // One swatch of every element (static ones keep shape; others settle).
  final ids = [for (var i = 1; i < El.count; i++) i];
  var k = 0;
  for (final id in ids) {
    final cx = 16 + (k % 6) * 32, cy = 20 + (k ~/ 6) * 44;
    // a cup to hold it
    for (var x = cx - 12; x <= cx + 12; x++) {
      w.paintCircle(x, cy + 12, 0, El.wall);
    }
    for (var y = cy - 6; y <= cy + 12; y++) {
      w.paintCircle(cx - 12, y, 0, El.wall);
      w.paintCircle(cx + 12, y, 0, El.wall);
    }
    w.paintCircle(cx, cy + 5, 6, id);
    k++;
  }
}

Uint8List _png(int w, int h, Uint8List rgba) {
  final raw = BytesBuilder();
  for (var y = 0; y < h; y++) {
    raw.addByte(0);
    raw.add(Uint8List.sublistView(rgba, y * w * 4, (y + 1) * w * 4));
  }
  final idat = ZLibCodec().encode(raw.toBytes());
  final b = BytesBuilder();
  b.add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final len = ByteData(4)..setUint32(0, data.length);
    b.add(len.buffer.asUint8List());
    final td = [...type.codeUnits, ...data];
    b.add(td);
    final crc = ByteData(4)..setUint32(0, _crc(td));
    b.add(crc.buffer.asUint8List());
  }

  final ihdr = ByteData(13)
    ..setUint32(0, w)
    ..setUint32(4, h)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  chunk('IHDR', ihdr.buffer.asUint8List());
  chunk('IDAT', idat);
  chunk('IEND', []);
  return b.toBytes();
}

int _crc(List<int> d) {
  var c = 0xFFFFFFFF;
  for (final x in d) {
    c ^= x;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}
