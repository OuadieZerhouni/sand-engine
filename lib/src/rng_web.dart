/// Web variant of the simulation RNG: JavaScript numbers have no 64-bit
/// integers, so this is a 32-bit xorshift pair with the same API as the
/// native xorshift64 (`rng_native.dart`). Sequences differ from native, so
/// determinism holds per platform only (as documented in NOTES.md).
class Rng {
  Rng(int seed) {
    var a = (seed ^ 0x9E3779B9) & 0xFFFFFFFF;
    var b = ((seed * 31) ^ 0x85EBCA6B) & 0xFFFFFFFF;
    setStateWords(a == 0 ? 0x2545F491 : a, b == 0 ? 0x4F6CDD1D : b);
    for (var i = 0; i < 8; i++) {
      _n32();
    }
  }

  int _a = 1, _b = 2;

  int get stateLo => _a;
  int get stateHi => _b;
  void setStateWords(int lo, int hi) {
    _a = lo & 0xFFFFFFFF;
    _b = hi & 0xFFFFFFFF;
    if (_a == 0 && _b == 0) _a = 0x2545F491;
  }

  /// xorshift64-style generator over two 32-bit words (Marsaglia "xorwow"
  /// core without the Weyl counter), unsigned 32-bit output.
  int _n32() {
    var t = _a;
    final s = _b;
    _a = s;
    t = (t ^ (t << 11)) & 0xFFFFFFFF;
    t = t ^ (t >>> 8);
    _b = (t ^ s ^ (s >>> 19)) & 0xFFFFFFFF;
    return _b;
  }

  int two() => _n32() >>> 30;

  int rollAndBits() {
    final r = _n32();
    return (((r >>> 28) & 15) << 2) | (r & 3);
  }

  int below(int n) => (_n32() * n) ~/ 4294967296;

  int byte() => _n32() >>> 24;

  bool get coin => (_n32() & 1) == 1;

  double nextDouble() => _n32() / 4294967296.0;

  bool chance(double p) => nextDouble() < p;
}
