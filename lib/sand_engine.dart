/// Pure-Dart falling-sand physics core (no Flutter imports).
library;

export 'src/elements.dart';
export 'src/events.dart';
export 'src/reactions.dart' show Reaction, Reactions;
export 'src/rng.dart';
export 'src/world.dart'
    show
        World,
        Stage,
        WorldRender,
        WorldOverlays,
        WorldCodec,
        argbToRgbaWord,
        elementShadeArgb,
        kSaveVersion;
