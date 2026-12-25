// The simulation RNG: xorshift64 on native, a 32-bit variant on the web
// (JavaScript has no 64-bit integers). Same API on both.
export 'rng_native.dart' if (dart.library.js_interop) 'rng_web.dart';
