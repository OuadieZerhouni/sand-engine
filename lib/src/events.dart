/// Kinds of simulation event delivered to the app (sound, haptics, UI).
enum SimEventType { explosion, ignite, reactionFirst, phaseChange }

/// An event emitted by the simulation. Plain data; drained by the app once per
/// frame with `World.drainEvents()`.
class SimEvent {
  const SimEvent(this.type, this.x, this.y,
      {this.power = 0, this.from = 0, this.to = 0, this.pairKey, this.tag});

  final SimEventType type;
  final int x;
  final int y;

  /// Explosion power.
  final double power;

  /// Phase change / ignition: source and target element ids.
  final int from;
  final int to;

  /// reactionFirst: stable pair key (`lava+water`) for the discovery book.
  final String? pairKey;

  /// reactionFirst: reaction event tag.
  final String? tag;

  @override
  String toString() => switch (type) {
        SimEventType.explosion => 'explosion($x,$y,p=$power)',
        SimEventType.ignite => 'ignite($x,$y,$from->$to)',
        SimEventType.reactionFirst => 'reactionFirst($pairKey)',
        SimEventType.phaseChange => 'phaseChange($x,$y,$from->$to)',
      };
}
