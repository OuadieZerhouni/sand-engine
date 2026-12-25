part of 'world.dart';

/// Pixel format of [World.render] / [World.renderGlow]: one `Uint32` per
/// cell whose *memory* byte order is R, G, B, A (i.e. the integer value is
/// 0xAABBGGRR on little-endian hosts). This is what Flutter's
/// `decodeImageFromPixels(..., PixelFormat.rgba8888)` expects.
int argbToRgbaWord(int argb) {
  final a = (argb >>> 24) & 0xFF;
  final r = (argb >> 16) & 0xFF;
  final g = (argb >> 8) & 0xFF;
  final b = argb & 0xFF;
  return (a << 24) | (b << 16) | (g << 8) | r;
}

int _word(int r, int g, int b) {
  r = r < 0 ? 0 : (r > 255 ? 255 : r);
  g = g < 0 ? 0 : (g > 255 ? 255 : g);
  b = b < 0 ? 0 : (b > 255 ? 255 : b);
  return 0xFF000000 | (b << 16) | (g << 8) | r;
}

/// Blend two RGBA words; a in 0..256.
@pragma('vm:prefer-inline')
int _mix(int c1, int c2, int a) {
  final ia = 256 - a;
  final rb = (((c1 & 0xFF00FF) * ia + (c2 & 0xFF00FF) * a) >> 8) & 0xFF00FF;
  final g = (((c1 & 0x00FF00) * ia + (c2 & 0x00FF00) * a) >> 8) & 0x00FF00;
  return 0xFF000000 | rb | g;
}

/// Colour of element [id] for a per-cell [shade] byte as [WorldRender.render]
/// draws it at room temperature, as 0xAARRGGBB (UI swatches use this so they
/// match the canvas).
int elementShadeArgb(int id, int shade) {
  final w = _RenderLuts.i.shade[(id << 8) | (shade & 0xFF)];
  return 0xFF000000 | ((w & 0xFF) << 16) | (w & 0xFF00) | ((w >> 16) & 0xFF);
}

final class _RenderLuts {
  _RenderLuts() {
    final bg = argbToRgbaWord(Elements.all[El.empty].color);
    for (final d in Elements.all) {
      final c = d.color;
      final alt = d.colorAlt ?? c;
      final r = (c >> 16) & 0xFF, g = (c >> 8) & 0xFF, b = c & 0xFF;
      final ar = (alt >> 16) & 0xFF, ag = (alt >> 8) & 0xFF, ab = alt & 0xFF;
      for (var s = 0; s < 256; s++) {
        // High nibble: brightness. Low nibble: lean toward the second hue,
        // squared so most cells keep the base colour and a few stand out.
        final hi = s >> 4, lo = s & 15;
        final off = ((hi - 7.5) / 7.5 * d.colorVariance).round();
        final k = (lo * lo) / 225.0 * 0.85;
        var w = _word(
          (r + (ar - r) * k).round() + off,
          (g + (ag - g) * k).round() + off,
          (b + (ab - b) * k).round() + off,
        );
        // Gases read as translucent haze over the background.
        if (d.phase == Phase.gas) w = _mix(bg, w, 150 + hi * 4);
        shade[(d.id << 8) | s] = w;
      }
    }
    // Rock strata: a smooth brightness offset per band of rows, with a
    // gentle sideways wobble so layers are not ruler-straight.
    for (var k = 0; k < 64; k++) {
      final a = k / 64 * math.pi * 2;
      strata[k] = (9 * math.sin(a * 3) + 5 * math.sin(a * 7 + 1.3) + 3 * math.sin(a * 13 + 0.4)).round();
      wobble[k] = (2.2 * math.sin(a * 2) + 1.2 * math.sin(a * 5 + 2.1)).round() + 4;
    }
    // Molten rock: 16 temperature buckets (700 .. 1450 °C) × 16 shades.
    // Hot lava is mostly orange with darker red skin and a few yellow-hot
    // veins; as it cools the skin takes over and goes to black-red crust.
    const crust = [52, 22, 18];
    const skin = [150, 30, 12];
    const body = [236, 78, 22];
    const vein = [255, 150, 44];
    const core = [255, 214, 120];
    for (var tb = 0; tb < 16; tb++) {
      final heatF = (tb / 15.0).clamp(0.0, 1.0); // 0 = 700 °C, 1 = 1450 °C
      for (var s = 0; s < 16; s++) {
        List<int> base;
        if (s < 4) {
          base = skin;
        } else if (s < 12) {
          base = body;
        } else if (s < 15) {
          base = vein;
        } else {
          base = core;
        }
        // Darker skin dominates while cooling.
        final cool = (1 - heatF) * (1 - heatF);
        final keep = s < 4 ? (heatF * 0.9) : (1 - cool * 0.85);
        int ch(int k) => (crust[k] + (base[k] - crust[k]) * keep).round();
        lava[(tb << 4) | s] = _word(ch(0), ch(1), ch(2));
      }
    }
    // Fire by remaining life: deep red -> orange -> pale yellow.
    for (var l = 0; l < 64; l++) {
      final f = (l / 40).clamp(0.0, 1.0);
      int r, g, b;
      if (f < 0.5) {
        final k = f / 0.5;
        r = (176 + (255 - 176) * k).round();
        g = (40 + (120 - 40) * k).round();
        b = (14 + (30 - 14) * k).round();
      } else {
        final k = (f - 0.5) / 0.5;
        r = 255;
        g = (120 + (226 - 120) * k).round();
        b = (30 + (120 - 30) * k).round();
      }
      fire[l] = _word(r, g, b);
    }
    // Incandescence by temperature (450 °C .. 2050 °C in 25 °C steps).
    const stops = <List<num>>[
      [450, 110, 24, 10, 40],
      [800, 210, 60, 16, 140],
      [1200, 255, 130, 40, 200],
      [1600, 255, 205, 120, 230],
      [2050, 255, 244, 224, 245],
    ];
    for (var k = 0; k < 64; k++) {
      final tc = 450 + k * 25.0;
      var s = 0;
      while (s < stops.length - 2 && tc > stops[s + 1][0]) {
        s++;
      }
      final a = stops[s], b = stops[s + 1];
      final f = ((tc - a[0]) / (b[0] - a[0])).clamp(0.0, 1.0);
      int lerp(int idx) => (a[idx] + (b[idx] - a[idx]) * f).round();
      heat[k] = _word(lerp(1), lerp(2), lerp(3));
      heatAmt[k] = lerp(4);
    }
  }

  final Uint32List shade = Uint32List(El.count * 256);
  final Int8List strata = Int8List(64);
  final Uint8List wobble = Uint8List(64);
  final Uint32List lava = Uint32List(256);
  final Uint32List fire = Uint32List(64);
  final Uint32List heat = Uint32List(64);
  final Uint16List heatAmt = Uint16List(64);
  final int background = argbToRgbaWord(Elements.all[El.empty].color);
  final int elec = _word(255, 246, 200);
  final int lampLit = _word(255, 226, 122);

  /// Bloom weight per emissive element (0..255): big molten pools would
  /// otherwise swamp the picture; flames and sparks keep full strength.
  final Uint8List glowWeight = Uint8List.fromList([
    for (var e = 0; e < El.count; e++)
      switch (e) {
        El.lava => 120,
        El.moltenGlass || El.moltenMetal => 150,
        El.ember => 190,
        El.glitter => 140,
        _ => 255,
      },
  ]);

  /// Firework glitter hues (indexed by shade >> 5).
  final Uint32List glitter = Uint32List.fromList([
    _word(255, 92, 92), _word(255, 181, 71), _word(255, 236, 110),
    _word(120, 240, 130), _word(89, 216, 255), _word(140, 130, 255),
    _word(236, 120, 255), _word(255, 255, 255),
  ]);

  /// Thermal view ramp: 1024 entries over -200 .. 3000 °C (3.125 °C/step).
  late final Uint32List thermal = _buildThermal();

  static Uint32List _buildThermal() {
    const stops = <List<num>>[
      [-200, 200, 230, 255],
      [-60, 40, 90, 235],
      [0, 40, 170, 230],
      [22, 22, 26, 40],
      [60, 60, 30, 90],
      [150, 160, 40, 110],
      [400, 235, 60, 40],
      [900, 255, 150, 30],
      [1600, 255, 235, 110],
      [3000, 255, 255, 255],
    ];
    final out = Uint32List(1024);
    for (var k = 0; k < 1024; k++) {
      final tc = -200 + k * 3.125;
      var s = 0;
      while (s < stops.length - 2 && tc > stops[s + 1][0]) {
        s++;
      }
      final a = stops[s], b = stops[s + 1];
      final f = ((tc - a[0]) / (b[0] - a[0])).clamp(0.0, 1.0);
      int lerp(int idx) => (a[idx] + (b[idx] - a[idx]) * f).round();
      out[k] = _word(lerp(1), lerp(2), lerp(3));
    }
    return out;
  }

  static final _RenderLuts i = _RenderLuts();
}

extension _Render on World {
  void _buildRenderLuts() {
    _RenderLuts.i; // force init
  }

  /// Colour of one non-empty cell (shared by render and renderGlow).
  @pragma('vm:prefer-inline')
  int _cellColor(int i, int e, _RenderLuts L) {
    if (e == El.glitter) {
      final base = L.glitter[shade[i] >> 5];
      final l = life[i];
      return l >= 20 ? base : _mix(L.background, base, 56 + l * 10);
    }
    if (e == El.fire) {
      var l = life[i] + ((shade[i] >> 6) - 2);
      if (l < 0) l = 0;
      if (l > 63) l = 63;
      return L.fire[l];
    }
    if (e == El.lava) {
      var tb = ((temp[i] - 700) * 0.02).toInt(); // 50 °C per bucket
      if (tb < 0) tb = 0;
      if (tb > 15) tb = 15;
      return L.lava[(tb << 4) | (shade[i] >> 4)];
    }
    var c = L.shade[(e << 8) | shade[i]];
    final t = World._t;
    if (t.conductive[e] != 0) {
      final l = life[i];
      if (l != 0) {
        if (e == El.lamp) {
          final g = l >> 3;
          if (g > 0) c = _mix(c, L.lampLit, g >= 12 ? 256 : 96 + g * 13);
        }
        final s = l & 7;
        if (s >= 3) {
          c = _mix(c, L.elec, 210);
        } else if (s > 0) {
          c = _mix(c, L.elec, 90);
        }
      }
    }
    final tc = temp[i];
    if (t.emissive[e] == 0) {
      if (tc > 450) {
        var k = ((tc - 450) * 0.04).toInt();
        if (k > 63) k = 63;
        c = _mix(c, L.heat[k], L.heatAmt[k]);
      }
    }
    return c;
  }
}

/// Adds [o] to every channel of an RGBA word (clamped).
@pragma('vm:prefer-inline')
int _shift(int c, int o) => _word((c & 0xFF) + o, ((c >> 8) & 0xFF) + o, ((c >> 16) & 0xFF) + o);

extension WorldRender on World {
  /// Render every cell into [out] (length >= width*height, row-major,
  /// RGBA memory order – see [argbToRgbaWord]).
  void render(Uint32List out) {
    final n = width * height;
    if (out.length < n) throw ArgumentError('render buffer too small');
    final L = _RenderLuts.i;
    final bg = L.background;
    final el = this.el;
    final strata = L.strata, wobble = L.wobble;
    var i = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++, i++) {
        final e = el[i];
        if (e == 0) {
          out[i] = bg;
        } else if (e == El.stone) {
          // Layered rock: bands of rows, gently wavy.
          out[i] = _shift(_cellColor(i, e, L), strata[(y + wobble[(x >> 2) & 63]) & 63]);
        } else {
          out[i] = _cellColor(i, e, L);
        }
      }
    }
  }

  /// Low-resolution emissive buffer for bloom: each output pixel averages a
  /// [factor]×[factor] block of light emission (fire, lava, sparks, lit
  /// lamps, incandescent hot cells). Non-emitting areas are black. Output is
  /// ceil(width/factor) × ceil(height/factor), RGBA memory order, alpha 255;
  /// intended to be blurred and composited additively.
  void renderGlow(Uint32List lowRes, int factor) {
    final lw = (width + factor - 1) ~/ factor;
    final lh = (height + factor - 1) ~/ factor;
    if (lowRes.length < lw * lh) throw ArgumentError('glow buffer too small');
    final L = _RenderLuts.i;
    final t = World._t;
    final emissive = t.emissive, conductive = t.conductive;
    final accR = Int32List(lw), accG = Int32List(lw), accB = Int32List(lw);
    final w = width, h = height;
    final el = this.el;
    final gw = L.glowWeight;
    // Gain 1.4: a lone flame still reads, a lava lake does not white out.
    final norm = 1.4 / (factor * factor * 255);
    for (var ly = 0; ly < lh; ly++) {
      accR.fillRange(0, lw, 0);
      accG.fillRange(0, lw, 0);
      accB.fillRange(0, lw, 0);
      final y0 = ly * factor;
      final y1 = y0 + factor < h ? y0 + factor : h;
      for (var y = y0; y < y1; y++) {
        final row = y * w;
        for (var lx = 0; lx < lw; lx++) {
          final x0 = lx * factor;
          final x1 = x0 + factor < w ? x0 + factor : w;
          var r = 0, g = 0, b = 0;
          for (var x = x0; x < x1; x++) {
            final i = row + x;
            final e = el[i];
            if (e == 0) continue;
            var c = 0, a = 0;
            var lit = false;
            if (emissive[e] != 0) {
              c = _cellColor(i, e, L);
              a = gw[e];
              lit = true;
            } else if (conductive[e] != 0 && life[i] != 0) {
              final l = life[i];
              if (e == El.lamp && (l >> 3) > 0) {
                c = L.lampLit;
                a = 120 + (l >> 3) * 5;
                lit = true;
              } else if ((l & 7) >= 3) {
                c = L.elec;
                a = 160;
                lit = true;
              }
            }
            if (!lit) {
              // A hot cell glows even while a battery keeps it energised
              // (an idle igniter or wire past 450 °C used to lose its bloom
              // here while render() kept tinting it red).
              final tc = temp[i];
              if (tc <= 450) continue;
              var k = ((tc - 450) * 0.04).toInt();
              if (k > 63) k = 63;
              c = L.heat[k];
              a = L.heatAmt[k];
            }
            r += (c & 0xFF) * a;
            g += ((c >> 8) & 0xFF) * a;
            b += ((c >> 16) & 0xFF) * a;
          }
          accR[lx] += r;
          accG[lx] += g;
          accB[lx] += b;
        }
      }
      final orow = ly * lw;
      for (var lx = 0; lx < lw; lx++) {
        lowRes[orow + lx] = _word((accR[lx] * norm).toInt(),
            (accG[lx] * norm).toInt(), (accB[lx] * norm).toInt());
      }
    }
  }
}

/// Diagnostic views for the app's overlay toggle (Heat / Air).
extension WorldOverlays on World {
  /// Thermal map: every cell coloured by temperature (cold blue → ambient
  /// dark → red → yellow → white), with a faint hint of the material so
  /// shapes stay readable. Same buffer format as [WorldRender.render].
  void renderHeat(Uint32List out) {
    final n = width * height;
    if (out.length < n) throw ArgumentError('render buffer too small');
    final L = _RenderLuts.i;
    final lut = L.thermal;
    final el = this.el;
    for (var i = 0; i < n; i++) {
      var k = ((temp[i] + 200) * 0.32).toInt();
      if (k < 0) k = 0;
      if (k > 1023) k = 1023;
      final hc = lut[k];
      final e = el[i];
      out[i] = e == 0 ? hc : _mix(hc, _cellColor(i, e, L), 46);
    }
  }

  /// Air view: the scene dimmed to a quarter, red where pressure is high,
  /// blue where it is low, and bright teal where the air moves fast.
  void renderAir(Uint32List out) {
    final n = width * height;
    if (out.length < n) throw ArgumentError('render buffer too small');
    final L = _RenderLuts.i;
    final el = this.el;
    final w = width, aw = airW;
    for (var y = 0; y < height; y++) {
      final arow = (y >> 2) * aw;
      final row = y * w;
      for (var x = 0; x < w; x++) {
        final i = row + x;
        final e = el[i];
        final base = e == 0 ? L.background : _cellColor(i, e, L);
        var r = ((base & 0xFF) * 0.28).toInt() + 8;
        var g = (((base >> 8) & 0xFF) * 0.28).toInt() + 10;
        var b = (((base >> 16) & 0xFF) * 0.28).toInt() + 16;
        final ai = arow + (x >> 2);
        final p = pressure[ai];
        final sp = math.sqrt(vx[ai] * vx[ai] + vy[ai] * vy[ai]);
        if (p > 0) {
          final f = p > 8 ? 1.0 : p / 8;
          r += (230 * f).toInt();
          g += (40 * f).toInt();
          b += (50 * f).toInt();
        } else if (p < 0) {
          final f = p < -8 ? 1.0 : -p / 8;
          r += (40 * f).toInt();
          g += (90 * f).toInt();
          b += (240 * f).toInt();
        }
        if (sp > 0.05) {
          final f = sp > 3 ? 1.0 : sp / 3;
          r += (30 * f).toInt();
          g += (200 * f).toInt();
          b += (180 * f).toInt();
        }
        out[i] = _word(r, g, b);
      }
    }
  }
}
