// The web player is the default; `dart.library.io` picks the placeholder
// when the example is run on a native platform.
export 'player_web.dart' if (dart.library.io) 'player_stub.dart';
