import 'dart:typed_data';

/// Matter phase. Drives which movement rule runs for a cell.
enum Phase { empty, solid, powder, liquid, gas, energy }

/// Small set of per-element special update functions. Everything else is
/// data (fields of [ElementDef]) or the reaction table.
enum Behavior {
  none,
  fire,
  ember,
  spark,
  battery,
  clone,
  voidSink,
  heater,
  cooler,
  plant,
  seed,
  fan,
  lightning,
  // Appended for the app (Dustlet): ordinals must stay stable too.
  rocket,
  glitter,
  cloud,
}

/// Stable element ids. NEVER renumber: saves depend on them. New elements are
/// appended at the end only.
abstract final class El {
  static const int empty = 0;
  static const int wall = 1;
  static const int sand = 2;
  static const int water = 3;
  static const int stone = 4;
  static const int wood = 5;
  static const int fire = 6;
  static const int smoke = 7;
  static const int steam = 8;
  static const int ice = 9;
  static const int snow = 10;
  static const int lava = 11;
  static const int oil = 12;
  static const int gunpowder = 13;
  static const int acid = 14;
  static const int salt = 15;
  static const int saltwater = 16;
  static const int plant = 17;
  static const int metal = 18;
  static const int glass = 19;
  static const int moltenGlass = 20;
  static const int spark = 21;
  static const int battery = 22;
  static const int gas = 23;
  static const int nitro = 24;
  static const int c4 = 25;
  static const int ash = 26;
  static const int ember = 27;
  static const int clone = 28;
  static const int voidEl = 29;
  static const int heater = 30;
  static const int cooler = 31;
  static const int mercury = 32;
  static const int mud = 33;
  static const int rust = 34;
  static const int coal = 35;
  static const int lamp = 36;
  static const int fan = 37;
  static const int seed = 38;
  static const int lightning = 39;
  // Appended after the starter roster.
  static const int moltenMetal = 40;
  static const int wax = 41;
  static const int moltenWax = 42;
  static const int igniter = 43;
  // Appended for the app's starter scenes (Dustlet v1).
  static const int firework = 44;
  static const int rocket = 45;
  static const int glitter = 46;
  static const int thermite = 47;
  static const int cloud = 48;

  /// Number of ids in use (max id + 1).
  static const int count = 49;
}

/// Marker used in [ElementDef.igniteTo]-derived tables meaning "explode".
const int kExplode = -2;

/// One element, fully described by data.
class ElementDef {
  const ElementDef({
    required this.id,
    required this.key,
    required this.name,
    required this.phase,
    this.density = 1.0,
    this.flow = 0,
    this.viscosity = 0.0,
    this.conductivity = 0.05,
    this.heatCapacity = 1.0,
    this.coolRate,
    this.meltAt,
    this.meltTo,
    this.boilAt,
    this.boilTo,
    this.freezeAt,
    this.freezeTo,
    this.condenseAt,
    this.condenseTo,
    this.igniteAt,
    this.igniteTo,
    this.flammability = 0.0,
    this.explosivePower = 0.0,
    this.lifeMin = 0,
    this.lifeMax = 0,
    this.decayTo,
    this.decayAltTo,
    this.decayAltChance = 0.0,
    required this.color,
    this.colorVariance = 8,
    this.colorAlt,
    this.emissive = false,
    this.conductive = false,
    this.sparkHeat = 0.0,
    this.defaultTemp = 22.0,
    this.hardness = 0,
    this.acidProof = false,
    this.behavior = Behavior.none,
  });

  /// Stable id (save format depends on it).
  final int id;

  /// Stable machine key (used in reaction pair keys for the discovery book).
  final String key;

  /// Display name (English placeholder; the app localises by [key]).
  final String name;
  final Phase phase;

  /// Relative density (water = 1). Gases are tiny; solids irrelevant.
  final double density;

  /// Liquids: how far (cells) a surface cell scans sideways for a drop.
  final int flow;

  /// Probability per step of skipping lateral/diagonal movement (0 = runny).
  final double viscosity;

  /// Heat conduction coefficient. Must satisfy conductivity <= 0.2 *
  /// heatCapacity for the explicit scheme to stay stable (asserted at load).
  final double conductivity;
  final double heatCapacity;

  /// Fraction of (ambient - T) recovered per step. Defaults by phase.
  final double? coolRate;

  final double? meltAt;
  final int? meltTo;
  final double? boilAt;
  final int? boilTo;
  final double? freezeAt;
  final int? freezeTo;
  final double? condenseAt;
  final int? condenseTo;

  /// Ignition temperature. With [igniteTo] null and [explosivePower] > 0 the
  /// element explodes instead.
  final double? igniteAt;
  final int? igniteTo;

  /// 0..1: per-step chance to ignite once above [igniteAt]; also scales the
  /// chance that touching fire ignites it directly.
  final double flammability;
  final double explosivePower;

  /// Life range given at spawn. With [decayTo] set, life counts down each
  /// step and the cell becomes [decayTo] (or [decayAltTo] with
  /// [decayAltChance]) at zero. Without it, life is free per-element state
  /// (acid charges, plant growth budget, clone source, electric state).
  final int lifeMin;
  final int lifeMax;
  final int? decayTo;
  final int? decayAltTo;
  final double decayAltChance;

  /// Base colour, 0xAARRGGBB.
  final int color;

  /// +/- brightness variation applied through the per-cell shade.
  final int colorVariance;

  /// Optional second hue (0xAARRGGBB): a few cells lean toward it (chosen
  /// by the low bits of the per-cell shade), so a heap of sand or a bush
  /// reads as many grains and leaves rather than one flat colour.
  final int? colorAlt;
  final bool emissive;
  final bool conductive;

  /// Temperature added each time a spark passes through (conductive heating).
  final double sparkHeat;
  final double defaultTemp;

  /// Blast resistance compared against explosion power (255 = immune).
  final int hardness;
  final bool acidProof;
  final Behavior behavior;

  double? get upAt => meltAt ?? boilAt;
  int? get upTo => meltAt != null ? meltTo : boilTo;
  double? get downAt => freezeAt ?? condenseAt;
  int? get downTo => freezeAt != null ? freezeTo : condenseTo;
}

/// Registry of all elements, indexed by id.
abstract final class Elements {
  static const List<ElementDef> all = [
    ElementDef(
        id: El.empty, key: 'empty', name: 'Empty', phase: Phase.empty,
        density: 0, conductivity: 0.0005, heatCapacity: 1.0, coolRate: 0.02,
        color: 0xFF0E1116, colorVariance: 0, acidProof: true),
    ElementDef(
        id: El.wall, key: 'wall', name: 'Wall', phase: Phase.solid,
        conductivity: 0.004, heatCapacity: 4.0, color: 0xFF5B5F66,
        colorVariance: 5, hardness: 255, acidProof: true),
    ElementDef(
        id: El.sand, key: 'sand', name: 'Sand', phase: Phase.powder,
        density: 1.6, conductivity: 0.05, color: 0xFFD6BE8A,
        colorVariance: 14, colorAlt: 0xFFC89A5E, meltAt: 1000, meltTo: El.moltenGlass),
    ElementDef(
        id: El.water, key: 'water', name: 'Water', phase: Phase.liquid,
        density: 1.0, flow: 20, conductivity: 0.12, heatCapacity: 1.6,
        boilAt: 100, boilTo: El.steam, freezeAt: 0, freezeTo: El.ice,
        color: 0xFF2F6DB5, colorVariance: 6, colorAlt: 0xFF3E8FD6, conductive: true,
        sparkHeat: 1.5, defaultTemp: 20, acidProof: true),
    ElementDef(
        id: El.stone, key: 'stone', name: 'Stone', phase: Phase.solid,
        conductivity: 0.08, heatCapacity: 1.2, meltAt: 1100, meltTo: El.lava,
        color: 0xFF7D7A75, colorVariance: 12, colorAlt: 0xFF8C7766, hardness: 7),
    ElementDef(
        id: El.wood, key: 'wood', name: 'Wood', phase: Phase.solid,
        conductivity: 0.03, igniteAt: 280, igniteTo: El.ember,
        flammability: 0.25, color: 0xFF7A5434, colorVariance: 10, colorAlt: 0xFF5A3A22, hardness: 3),
    ElementDef(
        id: El.fire, key: 'fire', name: 'Fire', phase: Phase.energy,
        density: 0.0003, conductivity: 0.15, coolRate: 0, lifeMin: 18,
        lifeMax: 45, decayTo: El.empty, decayAltTo: El.smoke,
        decayAltChance: 0.35, color: 0xFFFF8A2A, colorVariance: 20,
        emissive: true, defaultTemp: 900, acidProof: true,
        behavior: Behavior.fire),
    ElementDef(
        id: El.smoke, key: 'smoke', name: 'Smoke', phase: Phase.gas,
        density: 0.0010, conductivity: 0.03, heatCapacity: 0.5, lifeMin: 80,
        lifeMax: 200, decayTo: El.empty, color: 0xFF74747C, colorVariance: 8,
        defaultTemp: 60, acidProof: true),
    ElementDef(
        id: El.steam, key: 'steam', name: 'Steam', phase: Phase.gas,
        density: 0.0006, conductivity: 0.02, heatCapacity: 2.0,
        coolRate: 0.003, condenseAt: 60, condenseTo: El.water, lifeMin: 600,
        lifeMax: 1200, decayTo: El.empty, color: 0xFFB8C4CE, colorVariance: 8,
        defaultTemp: 130, acidProof: true),
    ElementDef(
        id: El.ice, key: 'ice', name: 'Ice', phase: Phase.solid,
        conductivity: 0.1, heatCapacity: 1.5, coolRate: 0.0002, meltAt: 1,
        meltTo: El.water,
        color: 0xFFA9D6E5, colorVariance: 6, colorAlt: 0xFFCDEFF8, defaultTemp: -10, hardness: 2),
    ElementDef(
        id: El.snow, key: 'snow', name: 'Snow', phase: Phase.powder,
        density: 0.5, viscosity: 0.5, conductivity: 0.04, coolRate: 0.0002,
        meltAt: 1,
        meltTo: El.water, color: 0xFFEEF2F5, colorVariance: 4, colorAlt: 0xFFD5E4F2,
        defaultTemp: -10),
    ElementDef(
        id: El.lava, key: 'lava', name: 'Lava', phase: Phase.liquid,
        density: 2.6, flow: 3, viscosity: 0.75, conductivity: 0.12,
        heatCapacity: 2.0, coolRate: 0.00025, freezeAt: 800,
        freezeTo: El.stone,
        color: 0xFFFF5A1F, colorVariance: 18, emissive: true,
        defaultTemp: 1350, acidProof: true),
    ElementDef(
        id: El.oil, key: 'oil', name: 'Oil', phase: Phase.liquid,
        density: 0.8, flow: 14, viscosity: 0.2, conductivity: 0.05,
        heatCapacity: 1.2, igniteAt: 210, igniteTo: El.fire,
        flammability: 0.7, color: 0xFF6B4A22, colorVariance: 6, colorAlt: 0xFF4F3418),
    ElementDef(
        id: El.gunpowder, key: 'gunpowder', name: 'Gunpowder',
        phase: Phase.powder, density: 1.7, conductivity: 0.05,
        heatCapacity: 0.8, igniteAt: 170, flammability: 1.0,
        explosivePower: 3, color: 0xFF3E3C3A, colorVariance: 10, colorAlt: 0xFF57504A),
    ElementDef(
        id: El.acid, key: 'acid', name: 'Acid', phase: Phase.liquid,
        density: 1.1, flow: 16, conductivity: 0.08, heatCapacity: 1.2,
        lifeMin: 4, lifeMax: 7, color: 0xFF9BE22D, colorVariance: 10, colorAlt: 0xFFC8F04A,
        acidProof: true),
    ElementDef(
        id: El.salt, key: 'salt', name: 'Salt', phase: Phase.powder,
        density: 2.1, conductivity: 0.06, color: 0xFFE8E4DC, colorVariance: 8, colorAlt: 0xFFF6F3EC),
    ElementDef(
        id: El.saltwater, key: 'saltwater', name: 'Salt Water',
        phase: Phase.liquid, density: 1.03, flow: 20, conductivity: 0.12,
        heatCapacity: 1.6, boilAt: 102, boilTo: El.steam, freezeAt: -6,
        freezeTo: El.ice, color: 0xFF3C7FA8, colorVariance: 6, colorAlt: 0xFF4E9AB8,
        conductive: true, sparkHeat: 1.0, defaultTemp: 20, acidProof: true),
    ElementDef(
        id: El.plant, key: 'plant', name: 'Plant', phase: Phase.solid,
        conductivity: 0.05, heatCapacity: 1.2, igniteAt: 230,
        igniteTo: El.fire, flammability: 0.4, color: 0xFF4E8A3A,
        colorVariance: 14, colorAlt: 0xFF8DC94B, hardness: 1, behavior: Behavior.plant),
    ElementDef(
        id: El.metal, key: 'metal', name: 'Metal', phase: Phase.solid,
        conductivity: 0.19, meltAt: 1500, meltTo: El.moltenMetal,
        color: 0xFF8E959C, colorVariance: 6, colorAlt: 0xFFA9B2BB, conductive: true, sparkHeat: 0.4,
        hardness: 10),
    ElementDef(
        id: El.glass, key: 'glass', name: 'Glass', phase: Phase.solid,
        conductivity: 0.06, meltAt: 1000, meltTo: El.moltenGlass,
        color: 0xFF9FC4C8, colorVariance: 4, colorAlt: 0xFFC2E6EA, hardness: 4, acidProof: true),
    ElementDef(
        id: El.moltenGlass, key: 'moltenGlass', name: 'Molten Glass',
        phase: Phase.liquid, density: 2.4, flow: 2, viscosity: 0.85,
        conductivity: 0.08, heatCapacity: 1.5, freezeAt: 800,
        freezeTo: El.glass, color: 0xFFFFA040, colorVariance: 12,
        emissive: true, defaultTemp: 1200, acidProof: true),
    ElementDef(
        id: El.spark, key: 'spark', name: 'Spark', phase: Phase.energy,
        density: 0.0001, conductivity: 0.1, coolRate: 0, lifeMin: 2,
        lifeMax: 3, decayTo: El.empty, color: 0xFFFFF4B0, colorVariance: 6,
        emissive: true, defaultTemp: 400, acidProof: true,
        behavior: Behavior.spark),
    ElementDef(
        id: El.battery, key: 'battery', name: 'Battery', phase: Phase.solid,
        conductivity: 0.05, heatCapacity: 2.0, color: 0xFF8A7B3A,
        colorVariance: 4, hardness: 5, behavior: Behavior.battery),
    ElementDef(
        id: El.gas, key: 'gas', name: 'Gas', phase: Phase.gas,
        density: 0.0008, conductivity: 0.03, heatCapacity: 0.5, igniteAt: 180,
        igniteTo: El.fire, flammability: 1.0, color: 0xFF9AA67A,
        colorVariance: 6, acidProof: true),
    ElementDef(
        id: El.nitro, key: 'nitro', name: 'Nitro', phase: Phase.liquid,
        density: 1.6, flow: 6, conductivity: 0.05, igniteAt: 140,
        flammability: 1.0, explosivePower: 6, color: 0xFFB7C25A,
        colorVariance: 4),
    ElementDef(
        id: El.c4, key: 'c4', name: 'C-4', phase: Phase.solid,
        conductivity: 0.03, igniteAt: 500, flammability: 1.0,
        explosivePower: 9, color: 0xFFD8CFB0, colorVariance: 6, colorAlt: 0xFFC4B996),
    ElementDef(
        id: El.ash, key: 'ash', name: 'Ash', phase: Phase.powder,
        density: 0.6, viscosity: 0.2, conductivity: 0.03, heatCapacity: 0.6,
        color: 0xFF9A958F, colorVariance: 10, colorAlt: 0xFFB3ADA5),
    ElementDef(
        id: El.ember, key: 'ember', name: 'Ember', phase: Phase.powder,
        density: 0.9, conductivity: 0.12, coolRate: 0, lifeMin: 250,
        lifeMax: 500, decayTo: El.ash, color: 0xFFE2582A, colorVariance: 22,
        emissive: true, defaultTemp: 700, behavior: Behavior.ember),
    ElementDef(
        id: El.clone, key: 'clone', name: 'Clone', phase: Phase.solid,
        conductivity: 0.0, heatCapacity: 10, color: 0xFFC9B458,
        colorVariance: 3, hardness: 255, acidProof: true,
        behavior: Behavior.clone),
    ElementDef(
        id: El.voidEl, key: 'void', name: 'Void', phase: Phase.solid,
        conductivity: 0.0, heatCapacity: 10, color: 0xFF231A2E,
        colorVariance: 2, hardness: 255, acidProof: true,
        behavior: Behavior.voidSink),
    ElementDef(
        id: El.heater, key: 'heater', name: 'Heater', phase: Phase.solid,
        conductivity: 0.18, coolRate: 0, color: 0xFFB5523B, colorVariance: 3,
        defaultTemp: 450, hardness: 8, behavior: Behavior.heater),
    ElementDef(
        id: El.cooler, key: 'cooler', name: 'Cooler', phase: Phase.solid,
        conductivity: 0.18, coolRate: 0, color: 0xFF3B8DB5, colorVariance: 3,
        defaultTemp: -60, hardness: 8, behavior: Behavior.cooler),
    ElementDef(
        id: El.mercury, key: 'mercury', name: 'Mercury', phase: Phase.liquid,
        density: 13.5, flow: 12, conductivity: 0.15, heatCapacity: 0.8,
        color: 0xFFB8BEC4, colorVariance: 10, colorAlt: 0xFFD9DEE3, conductive: true,
        sparkHeat: 0.4, acidProof: true),
    ElementDef(
        id: El.mud, key: 'mud', name: 'Mud', phase: Phase.powder,
        density: 1.8, viscosity: 0.8, conductivity: 0.06, heatCapacity: 1.4,
        boilAt: 100, boilTo: El.sand, color: 0xFF5C4430, colorVariance: 8, colorAlt: 0xFF6E4E32),
    ElementDef(
        id: El.rust, key: 'rust', name: 'Rust', phase: Phase.powder,
        density: 2.0, viscosity: 0.6, conductivity: 0.05, color: 0xFF9A4E2B,
        colorVariance: 14, colorAlt: 0xFFB86A32),
    ElementDef(
        id: El.coal, key: 'coal', name: 'Coal', phase: Phase.powder,
        density: 1.4, viscosity: 0.6, conductivity: 0.04, heatCapacity: 1.2,
        igniteAt: 350, igniteTo: El.ember, flammability: 0.08,
        color: 0xFF26231F, colorVariance: 8, colorAlt: 0xFF3D3833, hardness: 2),
    ElementDef(
        id: El.lamp, key: 'lamp', name: 'Lamp', phase: Phase.solid,
        conductivity: 0.08, color: 0xFF4A4636, colorVariance: 3,
        conductive: true, sparkHeat: 0.2, hardness: 4),
    ElementDef(
        id: El.fan, key: 'fan', name: 'Fan', phase: Phase.solid,
        conductivity: 0.05, color: 0xFF6E7C86, colorVariance: 4, hardness: 5,
        behavior: Behavior.fan),
    ElementDef(
        id: El.seed, key: 'seed', name: 'Seed', phase: Phase.powder,
        density: 0.9, conductivity: 0.04, igniteAt: 250, igniteTo: El.fire,
        flammability: 0.5, color: 0xFF9C7A3C, colorVariance: 10, colorAlt: 0xFF7A5A2A,
        behavior: Behavior.seed),
    ElementDef(
        id: El.lightning, key: 'lightning', name: 'Lightning',
        phase: Phase.energy, density: 0.0001, conductivity: 0.19, coolRate: 0,
        lifeMin: 100, lifeMax: 100, color: 0xFFE8F0FF, colorVariance: 0,
        emissive: true, defaultTemp: 3000, acidProof: true,
        behavior: Behavior.lightning),
    ElementDef(
        id: El.moltenMetal, key: 'moltenMetal', name: 'Molten Metal',
        phase: Phase.liquid, density: 7.0, flow: 3, viscosity: 0.5,
        conductivity: 0.15, freezeAt: 1300, freezeTo: El.metal,
        color: 0xFFFFB050, colorVariance: 10, emissive: true,
        conductive: true, sparkHeat: 0.4, defaultTemp: 1600,
        acidProof: true),
    ElementDef(
        id: El.wax, key: 'wax', name: 'Wax', phase: Phase.solid,
        conductivity: 0.03, heatCapacity: 1.2, meltAt: 60,
        meltTo: El.moltenWax, igniteAt: 260, igniteTo: El.fire,
        flammability: 0.2, color: 0xFFEDE0C2, colorVariance: 4, hardness: 1),
    ElementDef(
        id: El.moltenWax, key: 'moltenWax', name: 'Molten Wax',
        phase: Phase.liquid, density: 0.9, flow: 4, viscosity: 0.5,
        conductivity: 0.04, heatCapacity: 1.2, freezeAt: 45, freezeTo: El.wax,
        igniteAt: 240, igniteTo: El.fire, flammability: 0.3,
        color: 0xFFF2D49A, colorVariance: 4, defaultTemp: 80),
    ElementDef(
        id: El.igniter, key: 'igniter', name: 'Igniter', phase: Phase.solid,
        conductivity: 0.15, color: 0xFF8C3A2E, colorVariance: 4,
        conductive: true, sparkHeat: 150, hardness: 8),
    // ---- appended for Dustlet v1 ----
    ElementDef(
        id: El.firework, key: 'firework', name: 'Firework',
        phase: Phase.powder, density: 1.2, conductivity: 0.05,
        igniteAt: 150, igniteTo: El.rocket, flammability: 1.0,
        color: 0xFFD2455A, colorVariance: 18, colorAlt: 0xFF4C86E8),
    ElementDef(
        id: El.rocket, key: 'rocket', name: 'Rocket', phase: Phase.energy,
        density: 0.0002, conductivity: 0.1, coolRate: 0, lifeMin: 22,
        lifeMax: 40, color: 0xFFFFE6A0, colorVariance: 6, emissive: true,
        defaultTemp: 600, acidProof: true, behavior: Behavior.rocket),
    ElementDef(
        id: El.glitter, key: 'glitter', name: 'Glitter', phase: Phase.energy,
        density: 0.0002, conductivity: 0.02, coolRate: 0, lifeMin: 35,
        lifeMax: 80, decayTo: El.empty, color: 0xFFFFD86B, colorVariance: 0,
        emissive: true, defaultTemp: 120, acidProof: true,
        behavior: Behavior.glitter),
    ElementDef(
        id: El.thermite, key: 'thermite', name: 'Thermite',
        phase: Phase.powder, density: 2.4, conductivity: 0.04,
        igniteAt: 450, igniteTo: El.moltenMetal, flammability: 0.35,
        color: 0xFF8E5B4A, colorVariance: 12, colorAlt: 0xFFA8745C),
    ElementDef(
        id: El.cloud, key: 'cloud', name: 'Cloud', phase: Phase.solid,
        conductivity: 0.02, heatCapacity: 1.0, color: 0xFFB9C4D0,
        colorVariance: 14, colorAlt: 0xFFE2E8EF, hardness: 1, acidProof: true,
        behavior: Behavior.cloud),
  ];

  static List<ElementDef> get byId => all;

  static final Map<String, ElementDef> byKey = {
    for (final d in all) d.key: d,
  };
}

/// Flattened typed-array view of the element table for the hot loops.
final class ElementTable {
  ElementTable._() {
    const n = El.count;
    assert(Elements.all.length == n);
    for (var i = 0; i < n; i++) {
      final d = Elements.all[i];
      if (d.id != i) {
        throw StateError('Element ${d.key} has id ${d.id} at index $i');
      }
      // Stability guard for the explicit heat scheme.
      if (d.conductivity > 0.2 * d.heatCapacity + 1e-9) {
        throw StateError('Element ${d.key}: conductivity too high for '
            'heatCapacity (unstable heat scheme)');
      }
      phase[i] = d.phase.index;
      behavior[i] = d.behavior.index;
      density[i] = d.density;
      flow[i] = d.flow;
      viscosity[i] = d.viscosity;
      cond[i] = d.conductivity;
      invCap[i] = 1.0 / d.heatCapacity;
      coolRate[i] = d.coolRate ?? _defaultCool(d.phase);
      upT[i] = d.upAt ?? double.infinity;
      upTo[i] = d.upTo ?? -1;
      downT[i] = d.downAt ?? double.negativeInfinity;
      downTo[i] = d.downTo ?? -1;
      ignT[i] = d.igniteAt ?? double.infinity;
      ignTo[i] = d.igniteAt == null
          ? -1
          : (d.igniteTo ?? (d.explosivePower > 0 ? kExplode : El.fire));
      flam[i] = d.flammability;
      power[i] = d.explosivePower;
      lifeMin[i] = d.lifeMin;
      lifeSpan[i] = d.lifeMax - d.lifeMin + 1;
      decayTo[i] = d.decayTo ?? -1;
      decayAltTo[i] = d.decayAltTo ?? -1;
      decayAlt[i] = d.decayAltChance;
      conductive[i] = d.conductive ? 1 : 0;
      sparkHeat[i] = d.sparkHeat;
      defaultTemp[i] = d.defaultTemp;
      hardness[i] = d.hardness;
      emissive[i] = d.emissive ? 1 : 0;
      airPush[i] = (d.phase == Phase.solid || d.phase == Phase.empty)
          ? 0.0
          : 1.0 / (1.0 + d.density * 4.0);
      isSolidLike[i] = d.phase == Phase.solid ? 1 : 0;
    }
    // Displacement table: probability*255 that mover a may swap into b when
    // moving in its natural direction.
    for (var a = 0; a < n; a++) {
      final pa = Elements.all[a].phase;
      final da = Elements.all[a].density;
      for (var b = 0; b < n; b++) {
        final pb = Elements.all[b].phase;
        final db = Elements.all[b].density;
        var v = 0;
        if (pa == Phase.solid || pa == Phase.empty) {
          v = 0;
        } else if (pb == Phase.empty) {
          v = 255;
        } else if (pb == Phase.solid) {
          v = 0;
        } else {
          switch (pa) {
            case Phase.powder:
              if (pb == Phase.gas || pb == Phase.energy) {
                v = 255;
              } else if (pb == Phase.liquid && da > db) {
                v = 140;
              } else if (pb == Phase.powder && da > db * 1.5) {
                v = 25;
              }
            case Phase.liquid:
              if (pb == Phase.gas || pb == Phase.energy) {
                v = 255;
              } else if (pb == Phase.liquid && da > db) {
                v = 110;
              } else if (pb == Phase.powder && da > db) {
                v = 80;
              }
            case Phase.gas:
              if (pb == Phase.gas && da < db) v = 60;
            default:
              v = 0;
          }
        }
        displace[a * n + b] = v;
      }
    }
  }

  static double _defaultCool(Phase p) => switch (p) {
        Phase.empty => 0.02,
        Phase.solid => 0.0003,
        Phase.powder => 0.0005,
        Phase.liquid => 0.0006,
        Phase.gas => 0.004,
        Phase.energy => 0.0,
      };

  static final ElementTable t = ElementTable._();

  final Uint8List phase = Uint8List(El.count);
  final Uint8List behavior = Uint8List(El.count);
  final Float64List density = Float64List(El.count);
  final Uint8List flow = Uint8List(El.count);
  final Float64List viscosity = Float64List(El.count);
  final Float64List cond = Float64List(El.count);
  final Float64List invCap = Float64List(El.count);
  final Float64List coolRate = Float64List(El.count);
  final Float64List upT = Float64List(El.count);
  final Int32List upTo = Int32List(El.count);
  final Float64List downT = Float64List(El.count);
  final Int32List downTo = Int32List(El.count);
  final Float64List ignT = Float64List(El.count);
  final Int32List ignTo = Int32List(El.count);
  final Float64List flam = Float64List(El.count);
  final Float64List power = Float64List(El.count);
  final Int32List lifeMin = Int32List(El.count);
  final Int32List lifeSpan = Int32List(El.count);
  final Int32List decayTo = Int32List(El.count);
  final Int32List decayAltTo = Int32List(El.count);
  final Float64List decayAlt = Float64List(El.count);
  final Uint8List conductive = Uint8List(El.count);
  final Float64List sparkHeat = Float64List(El.count);
  final Float64List defaultTemp = Float64List(El.count);
  final Uint8List hardness = Uint8List(El.count);
  final Uint8List emissive = Uint8List(El.count);
  final Float64List airPush = Float64List(El.count);
  final Uint8List isSolidLike = Uint8List(El.count);
  final Uint8List displace = Uint8List(El.count * El.count);
}

/// Phase ordinal constants matching [Phase.index] for the hot loops.
abstract final class Ph {
  static const int empty = 0;
  static const int solid = 1;
  static const int powder = 2;
  static const int liquid = 3;
  static const int gas = 4;
  static const int energy = 5;
}

/// Behavior ordinal constants matching [Behavior.index].
abstract final class Bh {
  static const int none = 0;
  static const int fire = 1;
  static const int ember = 2;
  static const int spark = 3;
  static const int battery = 4;
  static const int clone = 5;
  static const int voidSink = 6;
  static const int heater = 7;
  static const int cooler = 8;
  static const int plant = 9;
  static const int seed = 10;
  static const int fan = 11;
  static const int lightning = 12;
  static const int rocket = 13;
  static const int glitter = 14;
  static const int cloud = 15;
}
