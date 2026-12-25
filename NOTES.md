# sand_engine: design notes

Pure Dart (no Flutter imports). Written clean-room from general cellular-automaton
knowledge; no other falling-sand project's code was consulted.

```
dart test                                              # 159 tests
dart compile exe bench/bench.dart -o build/bench.exe   # AOT benchmark
build/bench.exe --stages --grids
dart run tool/snapshot.dart                            # build/snap_*.png look check
```

## Architecture

`lib/sand_engine.dart` exports the API; internals in `lib/src/`.

| file | role |
|---|---|
| `elements.dart` | `Phase`, `Behavior`, `El` (stable ids), `ElementDef` (all behaviour as data), `Elements.all` registry, `ElementTable` — the defs flattened into typed arrays (phase, density, thresholds, targets, conductivity, 44×44 *displacement* table…) for the hot loops |
| `reactions.dart` | `Reaction(a, b, chance, resultA, resultB, heatDelta, eventTag, spendA)`; table + 44×44 lookup (`(index<<1)|reversed`) |
| `rng.dart` | seeded xorshift64 (`world.rng`), the only randomness source |
| `world.dart` | `World` state + public API (paint, erase, heat, pushAir, step, events, sleep queries, hash) |
| `world_move.dart` | S1: update pass + powder/liquid/gas/fire movement, air drag |
| `world_heat.dart` | S2: conduction + ambient relaxation |
| `world_react.dart` | S3: reactions, ignition, explosions, the small behaviour switch (fire, ember, clone, void, heater, cooler, plant, seed, fan) |
| `world_air.dart` | S4: coarse air grid |
| `world_elec.dart` | S5: sparks, battery, lightning |
| `world_render.dart` | `render(Uint32List)`, `renderGlow(Uint32List, factor)` |
| `world_codec.dart` | `encode()` / `World.decode()` |

**Storage** (row-major, (0,0) top-left): `Uint16List el`, `Float32List temp` (°C),
`Int16List life`, `Uint8List shade`, `Uint8List flags` (bit0 = moved this step).
Air: `airW×airH` = ceil(w/4)×ceil(h/4) `Float32List pressure, vx, vy`.

**Step** (`world.step()`, fixed, 60 Hz): snapshot active chunks → air (S4) → heat
pass (S2) → update pass (bottom-up rows; horizontal direction alternates by
`(y + step) & 1`; every non-empty, not-yet-moved cell runs: temperature
transitions → lifetime decay → contact reaction → behaviour → electricity →
movement). Cells that move/swap set the moved flag on both cells, so nothing
moves twice per step. `World(…, stages: mask)` enables a cumulative subset of
S1–S5 (used by the per-stage benchmark).

**Movement rules.** Displacement is one 44×44 byte table: probability that
mover *a* may swap into *b* (empty = always; heavier powder into lighter
liquid/gas; heavier liquid into lighter liquid; lighter gas up through heavier
gas; nothing into solids). Powders fall (up to 3 cells/step through empty), then
slide diagonally (no squeezing between two diagonal solids; `viscosity` = skip
chance). Liquids fall, slide, then scan sideways up to `flow` cells and move
only if a drop exists there — so surfaces settle and their chunks can sleep.
Gases random-walk upward and dissipate by lifetime. Fire flickers upward.

**Chunk sleep (16×16).** Per-chunk countdown timer (10 steps). Any change at a
cell (`_touch`) refreshes its chunk and, if the cell is on a chunk border, the
neighbour chunk(s). Chunks also stay awake while any cell is *busy* without
visibly changing: a reactive orthogonal neighbour exists (even if the chance
roll failed — so rust/mud/plant growth keep running in still scenes), life is
decaying, electric state is non-idle, or temperature is drifting toward a
transition threshold (ice warming to melt). Heat: border cells also exchange
with neighbours in *sleeping* chunks and wake them on flux > 0.1 °C. Strong
wind wakes the chunks under it. Painting wakes.

**Heat (S2).** Each cell exchanges with right and lower neighbour in place;
pair coefficient `k = min(cond_a, cond_b)`, `ΔT_a = k·d/cap_a`. Every element
satisfies `cond ≤ 0.2·cap` (asserted at load), so no pair moves a side more
than 20 % of the difference → unconditionally stable, no overshoot. Then
relaxation toward 22 °C at a per-phase `coolRate`. Air (empty cells) is a
near-insulator by design (cond 0.0005, relaxes fast to ambient): heat moves by
contact, so snow/ice survive tens of seconds at room temperature (tested ≥90 %
left after 5 s) instead of melting in half a second. Temps clamped to [−273, 6000]. Phase changes keep the
cell's temperature; every pair has hysteresis (water boils 100 / steam
condenses 60, stone melts 1100 / lava freezes 800, …).

**Reactions & combustion (S3).** One orthogonal neighbour per update (random
start, first reactive one wins), table lookup, chance roll. Results spawn at the
result's default temp. `spendA` lets acid survive several dissolutions (charges
in `life`). Ignition: above `igniteAt`, chance `flammability` per step → `igniteTo`
or an explosion (`explosivePower`); fire/ember also ignite touching fuel
directly. Explosion: radius = power; inner 60 % turns open space into a
fireball, destroys solids with hardness < power, and throws loose powders
(and half the liquids) from the core up and out as ejecta (swap into a random
empty cell above the blast — mass preserved, leaves a crater); everything in
range is heated (chain reactions via heat); S4 adds a pressure + outward
velocity shock that keeps light material flying. Budget 48 explosions/step; excess
detonations degrade to a 1500 °C fire cell.

**Air (S4).** Semi-Lagrangian self-advection of velocity/pressure,
velocity += pressure gradient, pressure −= divergence, smoothing + decay;
mostly-solid air cells are walls; grid edge closed. Skipped entirely while calm
(max |v|+|p|/10 < 0.02 and no fan last step). Non-solid cells follow air
velocity with probability `(|v| − 0.35) / (1 + 4·density)`. Fans push a 4-cell
jet upward (a closed box then circulates).

**Electricity (S5).** Conductors (metal, water, saltwater, mercury, molten
metal, lamp, igniter) keep state in `life`: bits 0–2 phase (4 head, 3–1
refractory, 0 idle), bits 3+ glow counter. A head energises idle conductive
8-neighbours (flagged moved → exactly 1 cell/step, symmetric both ways — tested),
heats itself by `sparkHeat` (igniter = 150 °C/pulse) and heats flammable
neighbours +120 °C (spark detonates c4 / lights gas). Battery energises its
4 neighbours every step (pulse train with period 5). Lamp glows while its glow
counter > 0. Lightning: head races ≤10 cells/step downward leaving a short
3000 °C trail, then strikes (energise + heat + small blast).

**Events.** `drainEvents()` → `SimEvent` {explosion(x,y,power), ignite(from→to),
reactionFirst(pairKey like `lava+water`, tag), phaseChange(from→to)}. Per step:
≤8 explosion, ≤8 ignite, ≤16 phaseChange; `reactionFirst` is never dropped
(discovery book). Queue capped at 512 until drained.

**Render.** `render(Uint32List)` writes one word per cell in **memory byte order
R,G,B,A** (`0xAABBGGRR` on little-endian; feed to `decodeImageFromPixels` with
`PixelFormat.rgba8888`). Precomputed 16-shade LUT per element (base ± variance via
`shade`), gases blended toward the background (haze), fire coloured by remaining
life, lava darkens to crust below 1100 °C, conductors flash on a spark, lit
lamps glow, any non-emissive cell above 450 °C blends toward an incandescent
ramp (dull red → orange → yellow-white at ~2000 °C). `renderGlow(low, factor)`
writes a ceil(w/f)×ceil(h/f) additive emission buffer (black = no light) for the
Flutter side to blur into bloom.

**Save.** `encode()`: `SAND` magic, u16 version (1), w, h, stages, step count,
RNG state, element count; then RLE streams (varint run + value): ids, temps
(0.5 °C quantised, row-major delta, zigzag), life. Shade is cosmetic and
regenerated from a hash; air is transient. Decoding rejects bad magic, unknown
versions, unknown ids, truncation. A decoded world continues deterministically.
An empty 192×340 world encodes to < 64 bytes; apps should still deflate.

## Element table (ids are frozen; new ones append only)

| id | key | phase | notes |
|---|---|---|---|
| 1 | wall | solid | indestructible, insulating |
| 2 | sand | powder 1.6 | melts 1000 → moltenGlass; + water → mud |
| 3 | water | liquid 1.0, flow 20 | boils 100 → steam, freezes 0 → ice; conductive |
| 4 | stone | solid | melts 1100 → lava |
| 5 | wood | solid | ignites 280 → ember |
| 6 | fire | energy | life 18–45 → empty / smoke 35 %; holds ≥900 °C, ignites fuel |
| 7 | smoke | gas | life 80–200 |
| 8 | steam | gas | condenses 60 → water |
| 9 | ice | solid | melts 1 → water |
| 10 | snow | powder 0.5 | melts 1 → water |
| 11 | lava | liquid 2.6, viscous | freezes 800 → stone; + water → stone + steam |
| 12 | oil | liquid 0.8 | ignites 210 → fire |
| 13 | gunpowder | powder 1.7 | 170 °C → explosion p3 |
| 14 | acid | liquid 1.1 | dissolves everything not acid-proof (4–7 charges) |
| 15 | salt | powder 2.1 | + water → saltwater; melts ice/snow |
| 16 | saltwater | liquid 1.03 | boils 102, freezes −6; conductive; rusts metal faster |
| 17 | plant | solid | grows into water; seeds grow stalks; ignites 230 |
| 18 | metal | solid | melts 1500 → moltenMetal; conductive; rusts slowly |
| 19 | glass | solid | melts 1000; acid-proof |
| 20 | moltenGlass | liquid 2.4 | freezes 800 → glass |
| 21 | spark | energy | 2–3 steps; energises conductors |
| 22 | battery | solid | energises neighbours every step |
| 23 | gas | gas | ignites 180, flammability 1 (flash fire) |
| 24 | nitro | liquid 1.6 | 140 °C → explosion p6 |
| 25 | c4 | solid | 500 °C (or a powered wire touching it, +120 °C per pulse) → explosion p9 |
| 26 | ash | powder 0.6 | floats |
| 27 | ember | powder | glowing, 250–500 steps → ash, spawns flames |
| 28 | clone | solid | copies the first thing touching it into empty neighbours |
| 29 | void | solid | deletes whatever touches it |
| 30 | heater | solid | holds ≥450 °C |
| 31 | cooler | solid | holds ≤−60 °C |
| 32 | mercury | liquid 13.5 | conductive, sinks under everything |
| 33 | mud | powder 1.8, viscous | dries at 100 → sand |
| 34 | rust | powder 2.0 | product of metal + (salt)water |
| 35 | coal | powder 1.4 | ignites 350 → ember (slow burn) |
| 36 | lamp | solid | conductive; glows while powered |
| 37 | fan | solid | blows air upward |
| 38 | seed | powder | on sand/mud + water → plant with a growth budget |
| 39 | lightning | energy | bolt downward, strikes |
| 40 | moltenMetal | liquid 7.0 | freezes 1300 → metal |
| 41 | wax | solid | melts 60 → moltenWax; ignites 260 |
| 42 | moltenWax | liquid 0.9 | freezes 45; ignites 240 |
| 43 | igniter | solid | conductive; +150 °C per spark |

Reactions (16 hand-written + 26 generated acid rows = 42): lava+water, lava+ice,
moltenGlass+water, moltenMetal+water (quench); salt+water (dissolve); salt+ice,
salt+snow (de-ice); sand+water → mud; plant+water → plant; metal+water,
metal+saltwater → rust; fire+water/ice/snow, ember+water (extinguish);
smoke+water (scrub); acid + every non-acid-proof element.

## Benchmarks (AOT, `build/bench.exe`)

CPU: **AMD Ryzen 9 9950X 16-Core** (single thread used), Windows 11, Dart 3.12.2
(Flutter 3.44.8 SDK). Per configuration: scene setup + warm-up (a: 30 steps,
b: 1500 steps, c: 60 steps), then **300 measured steps**. *render* = `render()`
+ `renderGlow(factor 4)`. Scene (c) keeps injecting during the measured window:
every 6 steps a random fire/water/lava/gunpowder/oil/sand blob, every 30 steps a
c4 charge detonated by heat, every 10 steps an air push; it also has a
battery-driven wire, fans and a lava blob. Scene (a): random blobs of 32
active elements until 60 % filled. Scene (b): layered sand/water/oil/mud
landscape with heaps and platforms after 1500 settling steps.

### Per stage (cumulative stage masks, 192×340, ms per step)

Provenance, stated plainly: all five stages were written as gated passes
before the first test/benchmark run; no intermediate S1-only or S1–S2 builds
were benchmarked. This table runs the finished engine with
`World(stages: mask)` (one AOT binary, `--stages`), which isolates each
stage's cost but is not a record of incremental builds.

| stages | scene | sim med | sim p95 | render med | render p95 | total med | total p95 | awake chunks |
|---|---|---|---|---|---|---|---|---|
| S1 movement | a | 0.88 | 1.17 | 0.52 | 0.78 | 1.40 | 1.87 | 259/264 |
| S1 movement | b | 0.12 | 0.12 | 0.32 | 0.34 | 0.44 | 0.46 | 0/264 |
| S1 movement | c | 0.29 | 0.35 | 0.30 | 0.34 | 0.59 | 0.68 | 97/264 |
| +S2 heat | a | 1.97 | 2.15 | 0.53 | 0.60 | 2.50 | 2.75 | 264/264 |
| +S2 heat | b | 0.11 | 0.12 | 0.31 | 0.32 | 0.42 | 0.43 | 0/264 |
| +S2 heat | c | 0.73 | 0.93 | 0.31 | 0.32 | 1.04 | 1.25 | 146/264 |
| +S3 reactions | a | 2.21 | 2.81 | 0.65 | 0.84 | 2.87 | 3.63 | 264/264 |
| +S3 reactions | b | 0.20 | 0.21 | 0.53 | 0.53 | 0.73 | 0.74 | 0/264 |
| +S3 reactions | c | 1.56 | 2.23 | 0.56 | 0.61 | 2.11 | 2.84 | 188/264 |
| +S4 air | a | 3.21 | 3.99 | 0.83 | 1.04 | 4.05 | 5.03 | 264/264 |
| +S4 air | b | 0.11 | 0.21 | 0.31 | 0.54 | 0.42 | 0.75 | 0/264 |
| +S4 air | c | 1.90 | 2.78 | 0.39 | 0.59 | 2.29 | 3.38 | 263/264 |
| +S5 electricity | a | 2.93 | 3.87 | 0.75 | 0.96 | 3.66 | 4.87 | 264/264 |
| +S5 electricity | b | 0.11 | 0.12 | 0.31 | 0.34 | 0.42 | 0.45 | 0/264 |
| +S5 electricity | c | 1.90 | 2.89 | 0.39 | 0.61 | 2.29 | 3.50 | 263/264 |

(Scene c with S1 only is cheap because nothing burns/explodes; awake-chunk
counts differ per mask for the same reason. Run-to-run noise is about
±0.3 ms at p95, so adjacent rows can invert.)

### Full engine, all grids (ms per step)

| grid | scene | sim med | sim p95 | render med | render p95 | **total med** | **total p95** |
|---|---|---|---|---|---|---|---|
| 128×228 | a mix 60 % | 1.16 | 1.59 | 0.29 | 0.42 | 1.45 | 2.01 |
| 128×228 | b settled | 0.15 | 0.18 | 0.23 | 0.24 | 0.38 | 0.41 |
| 128×228 | c chaos | 1.05 | 1.47 | 0.23 | 0.32 | 1.28 | 1.79 |
| 160×284 | a | 2.34 | 3.12 | 0.60 | 0.81 | 2.95 | 3.90 |
| 160×284 | b | 0.15 | 0.15 | 0.38 | 0.39 | 0.53 | 0.53 |
| 160×284 | c | 2.03 | 2.10 | 0.43 | 0.45 | 2.46 | 2.54 |
| 192×340 | a | 3.18 | 4.08 | 0.81 | 1.05 | 4.02 | 5.12 |
| 192×340 | b | 0.20 | 0.20 | 0.52 | 0.53 | 0.72 | 0.73 |
| **192×340** | **c chaos** | 2.60 | 2.93 | 0.54 | 0.61 | **3.14** | **3.54** |
| 256×455 | a | 6.60 | 8.45 | 1.70 | 2.01 | 8.31 | 10.44 |
| 256×455 | b | 0.20 | 0.36 | 0.54 | 0.94 | 0.75 | 1.30 |
| 256×455 | c | 3.09 | 4.79 | 0.62 | 0.98 | 3.71 | 5.77 |

### Re-run on the release candidate (2026-12-09, after the polish render and the final fixes)

Same AOT binary recipe and machine (`build/bench.exe --stages --grids`, Ryzen 9 9950X, Dart 3.12.2,
300 measured steps). Render includes `renderGlow` (now also blooming hot energised conductors). The
table above is the spike's original run, kept for comparison.

| grid | scene | sim med | sim p95 | render med | render p95 | **total med** | **total p95** | was (total med) |
|---|---|---|---|---|---|---|---|---|
| 128×228 | a mix 60 % | 1.09 | 1.50 | 0.29 | 0.42 | 1.39 | 1.93 | 1.45 |
| 128×228 | b settled | 0.09 | 0.10 | 0.15 | 0.15 | 0.23 | 0.25 | 0.38 |
| 128×228 | c chaos | 0.95 | 0.99 | 0.22 | 0.23 | 1.17 | 1.22 | 1.28 |
| 160×284 | a | 1.75 | 2.34 | 0.46 | 0.64 | 2.21 | 2.98 | 2.95 |
| 160×284 | b | 0.08 | 0.08 | 0.23 | 0.23 | 0.31 | 0.31 | 0.53 |
| 160×284 | c | 1.35 | 1.41 | 0.30 | 0.32 | 1.65 | 1.74 | 2.46 |
| 192×340 | a | 2.54 | 3.27 | 0.68 | 0.87 | **3.23** | 4.12 | 4.02 |
| 192×340 | b | 0.11 | 0.11 | 0.33 | 0.33 | **0.44** | 0.44 | 0.72 |
| **192×340** | **c chaos** | 1.84 | 2.19 | 0.39 | 0.45 | **2.24** | **2.60** | 3.14 |
| 256×455 | a | 4.44 | 5.90 | 1.19 | 1.53 | 5.64 | 7.39 | 8.31 |
| 256×455 | b | 0.20 | 0.20 | 0.57 | 0.60 | 0.77 | 0.80 | 0.75 |
| 256×455 | c | 2.83 | 3.13 | 0.59 | 0.63 | 3.42 | 3.75 | 3.71 |

Per stage at 192×340, total med a / b / c: S1 1.37 / 0.45 / 0.57 · +S2 2.46 / 0.45 / 1.05 ·
+S3 2.72 / 0.44 / 1.56 · +S4 3.19 / 0.44 / 2.18 · +S5 3.29 / 0.44 / 2.21.

No regression: every 192×340 scene is faster than the spike's run (a 4.02 → 3.23, b 0.72 → 0.44,
c 3.14 → 2.24 ms median). Run-to-run noise is about ±0.3 ms, so read this as "no slower", not as a
measured speed-up of any one change. Still desktop-only: no iPhone has been measured.

**Gate: met.** 192×340 chaos = 3.14 ms median / 3.54 ms p95 (budget 8 ms).
Settled scene ≈ 0.7 ms, of which ~0.5 ms is the full-frame render. Largest
grid meeting 8 ms p95 in every scene: 192×340 (256×455 meets it in b and c;
scene a is 8.3 ms median / 10.4 ms p95). Caveat: measured on a desktop Ryzen 9
9950X only — **no iPhone has been measured**; expect an iPhone core to be
1.5–3× slower, which 192×340 still absorbs.

**If the device misses the budget, next steps in order:** (1) render only
dirty chunks into the persistent buffer (settled scenes → ~0.05 ms); (2) clear
`flags` only for active chunks; (3) run `step()` in a background isolate with
double-buffered `el/temp/life` and hand the RGBA frame over as
`TransferableTypedData` (sim off the UI thread, 1 frame latency); (4) port the
update/heat passes to a C core via `dart:ffi` over the same typed arrays (the
data layout was chosen for that: flat arrays + tables, no per-cell objects).

## Tests (126, all passing — `dart test`)

Pinned id table; mass conservation over 2000 steps on a ragged 70×50 closed box
(sand, water, oil+water, sand+oil, mercury+water+oil, ash+water, salt+oil);
density layering; piles/levelling; gas rise and dissipation; edge-column
no-wrap tests for powder/liquid/gas/fire on both edges plus heat; determinism
(same seed + same paints → identical hash after 1000 chaos steps, different
seed differs); no NaN/inf, clamped temps, valid ids after 1500 chaos steps;
one test per phase transition (17) and per ignitable element (11, explosives
assert the explosion event); one test per reaction (42) asserting the
`reactionFirst` event **and** the result cells; slow reaction (rust) still runs
in a settled world; fire→ember→ash+smoke; gunpowder chain; seed sprouting;
clone; void; chunk sleep (settles to 0 awake, paint wakes a sleeping chunk,
erasing support across a chunk border wakes the chunk above, heat crosses a
chunk border into a sleeping chunk in all four directions and wakes it);
snow/ice survive 5 s at room temperature; codec round trip + continued
determinism + rejection of garbage/unknown version/truncation; render/glow
sanity; symmetric spark propagation; battery lights lamp; igniter ignites fuel;
a powered wire detonates c4; lightning energises metal; explosion pressure
then calm; explosion throws sand above the pile; wind pushes powder; fan jet
lifts smoke.

## Known gaps

- Liquids only level within `flow` cells (water 20): long plateaus can keep a
  1-cell step; no communicating vessels / U-tube pressure.
- No latent heat; reaction products spawn at their default temperature.
- Saltwater boils to steam without leaving salt behind.
- Fans blow up only (no per-cell direction yet; `life` could store it).
- Air is a compressible toy model (no pressure projection); pressure itself
  does not move cells, only velocity drag. No heat → air convection.
- Gas in a sealed container never sleeps (random walk keeps it awake).
- Spark speed is 1 cell/step (60 cells/s) — long wires are slow.
- Explosion budget 48/step; very large gunpowder piles partly degrade to fire.
- Determinism is per platform build (IEEE float32 + same op order); not
  verified across CPU architectures yet (x64 vs arm64 should match but test it).
- Render redraws the full grid each frame (no dirty-chunk skip yet), and
  `renderGlow` allocates three small `Int32List`s per call (should be cached).
- `reactionFirst` "seen" flags are not saved: after `World.decode` each pair
  fires again. The app must own the persistent discovery book (dedupe by
  `pairKey`).
- `flags` is cleared for the whole grid every step (cheap, but could be
  per-active-chunk).

## Ideas cut / deferred

- Per-cell velocity/inertia (fixed max fall of 3 cells/step instead).
- Switch / insulator elements (wall and glass insulate; a switch needs UI
  state), directional fans, mercury vapour, acid fumes, burn residue per fuel
  beyond ember → ash.
- Pressure-driven cell movement and heat convection in the air grid.
- Isolate / FFI — not needed at the target grid on this machine.
- Incremental per-stage builds/benchmarks (see provenance note above).

## Dustlet additions (copied engine, 2026-12)

- Ids appended only (pinned in `test/ids_test.dart`): firework 44, rocket 45,
  glitter 46, thermite 47, cloud 48; `El.count` = 49. Behaviours `rocket`,
  `glitter`, `cloud`.
- Eight reactions added (book total 52); the old ash + water → mud entry was
  replaced by ember + snow → ash + water (mass-conservation test).
- `WorldOverlays.renderHeat` / `renderAir` for the app's Heat map and Air views.
- RNG is platform-split (`rng.dart` conditional export): xorshift64 natively,
  a 32-bit pair on the web, because dart2js has no 64-bit ints.
- The app re-arms `reactionFirst` by decoding (`World.decode(w.encode())`)
  after starter-scene settling and after a Discovery Book reset.
- Tests: `test/dustlet_additions_test.dart`.
