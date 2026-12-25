part of 'world.dart';

/// Save format v1 (little-endian):
///   "SAND" magic, u16 version, u16 width, u16 height, u8 stages,
///   u32 stepCount, u64 rng state, u16 element count at save time,
///   then three run-length streams (varint run, value):
///     ids (varint), temperatures (zigzag varint of the row-major delta of
///     round(t*2), i.e. 0.5 °C steps), life (zigzag varint).
/// Apps should additionally deflate the bytes when writing to disk.
/// Shade is cosmetic and regenerated from a hash; air is transient.
const int kSaveVersion = 1;

class _Writer {
  Uint8List _b = Uint8List(1024);
  int _n = 0;

  void _ensure(int k) {
    if (_n + k <= _b.length) return;
    var cap = _b.length * 2;
    while (cap < _n + k) {
      cap *= 2;
    }
    final nb = Uint8List(cap)..setRange(0, _n, _b);
    _b = nb;
  }

  void u8(int v) {
    _ensure(1);
    _b[_n++] = v & 0xFF;
  }

  void u16(int v) {
    u8(v);
    u8(v >> 8);
  }

  void u32(int v) {
    u16(v & 0xFFFF);
    u16((v >> 16) & 0xFFFF);
  }


  void varint(int v) {
    assert(v >= 0);
    while (v >= 0x80) {
      u8((v & 0x7F) | 0x80);
      v >>= 7;
    }
    u8(v);
  }

  void zigzag(int v) => varint(v >= 0 ? v << 1 : ((-v) << 1) - 1);

  Uint8List done() => Uint8List.sublistView(_b, 0, _n);
}

class _Reader {
  _Reader(this._b);
  final Uint8List _b;
  int _p = 0;

  int u8() {
    if (_p >= _b.length) throw const FormatException('Truncated save');
    return _b[_p++];
  }

  int u16() => u8() | (u8() << 8);
  int u32() => u16() | (u16() << 16);

  int varint() {
    var v = 0, s = 0;
    while (true) {
      final b = u8();
      v |= (b & 0x7F) << s;
      if (b < 0x80) return v;
      s += 7;
      if (s > 56) throw const FormatException('Bad varint');
    }
  }

  int zigzag() {
    final v = varint();
    return (v & 1) == 0 ? v >> 1 : -((v + 1) >> 1);
  }
}

int _cosmeticShade(int i) {
  var x = (i + 0x9E3779B9) & 0xFFFFFFFF;
  x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0xFFFFFFFF;
  x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0xFFFFFFFF;
  return (x ^ (x >> 16)) & 0xFF;
}

extension WorldCodec on World {
  /// Serialise the world (see format notes above).
  Uint8List encode() {
    final wr = _Writer();
    for (final c in 'SAND'.codeUnits) {
      wr.u8(c);
    }
    wr.u16(kSaveVersion);
    wr.u16(width);
    wr.u16(height);
    wr.u8(stages);
    wr.u32(stepCount & 0xFFFFFFFF);
    wr.u32(rng.stateLo);
    wr.u32(rng.stateHi);
    wr.u16(El.count);
    final n = width * height;

    void rle(int Function(int i) value, bool signed) {
      var i = 0;
      while (i < n) {
        final v = value(i);
        var j = i + 1;
        while (j < n && value(j) == v) {
          j++;
        }
        wr.varint(j - i);
        signed ? wr.zigzag(v) : wr.varint(v);
        i = j;
      }
    }

    rle((i) => el[i], false);
    // Temperatures: quantise to 0.5 °C, then delta-code along the row-major
    // scan so smooth gradients become runs of small values.
    final q = Int32List(n);
    for (var i = 0; i < n; i++) {
      q[i] = (temp[i] * 2).round();
    }
    rle((i) => i == 0 ? q[0] : q[i] - q[i - 1], true);
    rle((i) => life[i], true);
    return wr.done();
  }
}

World _decodeWorld(Uint8List bytes) {
  final r = _Reader(bytes);
  for (final c in 'SAND'.codeUnits) {
    if (r.u8() != c) throw const FormatException('Not a sand save');
  }
  final version = r.u16();
  if (version != kSaveVersion) {
    throw FormatException('Unsupported save version $version');
  }
  final w = r.u16(), h = r.u16();
  // World() only asserts its 4096 limit (debug builds): a corrupt header
  // must not allocate a 65535×65535 grid in release.
  if (w == 0 || h == 0 || w > 4096 || h > 4096) {
    throw const FormatException('Bad dimensions');
  }
  final stages = r.u8();
  final steps = r.u32();
  final rngLo = r.u32(), rngHi = r.u32();
  final savedCount = r.u16();
  if (savedCount > El.count) {
    throw FormatException('Save uses $savedCount elements; engine knows '
        '${El.count}');
  }
  final world = World(w, h, stages: stages);
  world.stepCount = steps;
  world.rng.setStateWords(rngLo, rngHi);
  final n = w * h;

  void rle(void Function(int i, int v) put, bool signed) {
    var i = 0;
    while (i < n) {
      final run = r.varint();
      final v = signed ? r.zigzag() : r.varint();
      if (run <= 0 || i + run > n) throw const FormatException('Bad run');
      for (var k = 0; k < run; k++) {
        put(i + k, v);
      }
      i += run;
    }
  }

  rle((i, v) {
    if (v < 0 || v >= El.count) throw FormatException('Unknown element $v');
    world.el[i] = v;
  }, false);
  var acc = 0;
  rle((i, v) {
    acc += v;
    world.temp[i] = World._clampT(acc / 2.0);
  }, true);
  rle((i, v) => world.life[i] = v, true);
  for (var i = 0; i < n; i++) {
    world.shade[i] = _cosmeticShade(i);
  }
  world.wakeAll();
  return world;
}
