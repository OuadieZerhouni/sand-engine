/// Seeded xorshift64 generator (native VM / AOT). All simulation randomness
/// goes through one instance (`World.rng`) so runs are reproducible from a
/// seed. The web build uses `rng_web.dart` (JavaScript has no 64-bit ints);
/// both expose the same API and the engine only calls that API.
class Rng {
  Rng(int seed) : _s = _mix(seed);

  int _s;

  /// Raw 64-bit state (native only; tests compare it).
  int get state => _s;
  set state(int v) => _s = v == 0 ? 0x2545F4914F6CDD1D : v;

  /// State as two unsigned 32-bit words (low, high), the save format.
  int get stateLo => _s & 0xFFFFFFFF;
  int get stateHi => (_s >>> 32) & 0xFFFFFFFF;
  void setStateWords(int lo, int hi) => state = (lo & 0xFFFFFFFF) | (hi << 32);

  static int _mix(int seed) {
    // splitmix64 finaliser so small seeds give well-spread states.
    var z = seed + 0x632BE59BD9B4E019;
    z = (z ^ (z >>> 30)) * 0x3C79AC492BA7B653;
    z = (z ^ (z >>> 27)) * 0x1C69B3F74AC4AE35;
    z = z ^ (z >>> 31);
    return z == 0 ? 0x2545F4914F6CDD1D : z;
  }

  /// Next raw 64-bit value.
  @pragma('vm:prefer-inline')
  int next() {
    var x = _s;
    x ^= x << 13;
    x ^= x >>> 7;
    x ^= x << 17;
    _s = x;
    return x;
  }

  /// Uniform 0..3 (top two bits).
  @pragma('vm:prefer-inline')
  int two() => next() >>> 62;

  /// One draw split as `(roll16 << 2) | bits2`: a uniform 0..15 roll (top
  /// nibble) and two independent low bits, from a single value.
  @pragma('vm:prefer-inline')
  int rollAndBits() {
    final r = next();
    return (((r >>> 60) & 15) << 2) | (r & 3);
  }

  /// Uniform integer in [0, n), n <= 2^31.
  @pragma('vm:prefer-inline')
  int below(int n) => ((next() >>> 33) * n) >>> 31;

  /// Uniform byte 0..255.
  @pragma('vm:prefer-inline')
  int byte() => next() >>> 56;

  /// Random boolean.
  @pragma('vm:prefer-inline')
  bool get coin => next() < 0;

  /// Uniform double in [0, 1).
  @pragma('vm:prefer-inline')
  double nextDouble() => (next() >>> 11) * (1.0 / 9007199254740992.0);

  @pragma('vm:prefer-inline')
  bool chance(double p) => nextDouble() < p;
}
