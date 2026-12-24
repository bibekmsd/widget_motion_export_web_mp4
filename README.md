# widget_motion_export_web_mp4

[![pub package](https://img.shields.io/pub/v/widget_motion_export_web_mp4.svg)](https://pub.dev/packages/widget_motion_export_web_mp4)
[![pub points](https://img.shields.io/pub/points/widget_motion_export_web_mp4)](https://pub.dev/packages/widget_motion_export_web_mp4/score)
[![CI](https://github.com/bibekmsd/widget_motion_export_web_mp4/actions/workflows/ci.yml/badge.svg)](https://github.com/bibekmsd/widget_motion_export_web_mp4/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

MP4 video in the browser for
[`widget_motion_export`](https://pub.dev/packages/widget_motion_export):
export any animated Flutter widget to **H.264 MP4** with the browser's own
encoder through [WebCodecs](https://developer.mozilla.org/docs/Web/API/WebCodecs_API).
No server, no FFmpeg, no WebAssembly codec to download. Works with both
web compilers, **dart2js and dart2wasm**.

Published by the verified publisher
[bibekgautam7.com.np](https://pub.dev/publishers/bibekgautam7.com.np).

## Install

```sh
flutter pub add widget_motion_export widget_motion_export_web_mp4
```

## Use

```dart
import 'package:widget_motion_export/widget_motion_export.dart';
import 'package:widget_motion_export_web_mp4/widget_motion_export_web_mp4.dart';

final result = await const MotionExporter().exportVideo(
  MotionSource.live(boundaryKey),
  encoder: WebMp4VideoEncoder(),
  config: const MotionExportConfig(fps: 30),
);
// result.bytes is the MP4; result.mimeType is 'video/mp4'.
```

Any `MotionSource` works: a widget on screen, a widget rendered off-screen
from `builder(t)`, or frames captured earlier. Each frame goes to the
browser's encoder as it is captured; only the compressed video is kept
until the end.

Check support before offering the option:

```dart
if (WebMp4VideoEncoder.isSupported &&
    await WebMp4VideoEncoder.canEncode(width: 720, height: 720)) {
  // Show "Export MP4".
}
```

## Options

```dart
WebMp4VideoEncoder(
  bitRate: 4000000,                       // bits/s; null: by frame size
  keyFrameInterval: Duration(seconds: 2), // seek points
  acceleration: WebMp4Acceleration.preferHardware,
  onFrameEncoded: (n, total) {},          // encoder progress
);
```

- **Codec.** The encoder tries H.264 High, then Main, then Constrained
  Baseline, at the lowest level that fits the size and frame rate.
  `codecUsed` gives the choice, such as `avc1.64001f`.
- **Bit rate.** By default 0.15 bits per pixel per frame, between
  250 kbit/s and 20 Mbit/s: about 1.6 Mbit/s for 600 x 600 at 30 fps.
- **Even sizes.** H.264 cannot encode an odd width or height, so one row
  or column repeating the edge pixels is added. `encodedWidth` and
  `encodedHeight` give the final size.
- **Colour.** Frames go to the browser as sRGB. The browser converts them
  to YUV and the MP4 is tagged with the colour space it reports.
  Transparency is composited onto the export's `backgroundColor` (black by
  default) first.
- **File layout.** The MP4 is written with the index (`moov`) first, so it
  starts playing before it has fully downloaded. B-frames, if a browser
  uses them, are handled with composition offsets.
- **Cancelling.** `MotionExportController.cancel()` closes the encoder and
  drops what it produced.

## Errors

Failures throw a `WebMp4Exception` with a `code`: `unsupportedPlatform`
(not a web build), `unsupportedBrowser` (no WebCodecs), `codecUnsupported`
(no H.264 encoder for this size), `encodeFailed` or `cancelled`.

## Browsers

| Chrome / Edge | Safari | Firefox |
| :-: | :-: | :-: |
| 94+ | 16.4+ | 130+ |

H.264 encoding also depends on the operating system and the build of the
browser. Some Linux builds of Chromium ship without it, so call
`canEncode` rather than checking the browser version.

## Platforms

| Web (JS) | Web (Wasm) | Android, iOS, macOS | Windows, Linux |
| :-: | :-: | :-: | :-: |
| ✅ | ✅ | use [`widget_motion_export_mp4`](https://pub.dev/packages/widget_motion_export_mp4) | not yet |

The package can be imported on every platform, so one app can pick an
encoder at run time:

```dart
final encoder = kIsWeb ? WebMp4VideoEncoder() : Mp4VideoEncoder();
```

Outside the web, `WebMp4VideoEncoder.isSupported` is `false` and starting
an export throws a `WebMp4Exception`.

## License

MIT. See [LICENSE](LICENSE).
