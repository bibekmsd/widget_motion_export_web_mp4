import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// Native builds cannot play the MP4 inline.
Widget mp4Player(Uint8List mp4) => const SizedBox.shrink();

/// Native builds do not download.
void downloadMp4(Uint8List mp4, String name) {}
