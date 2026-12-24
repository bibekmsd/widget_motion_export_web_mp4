## 0.1.0

First release.

* `WebMp4VideoEncoder`, a `MotionVideoEncoder` for `widget_motion_export`
  that writes H.264 MP4 in the browser with WebCodecs, on dart2js and
  dart2wasm.
* A pure-Dart MP4 muxer with the index first for progressive playback,
  and composition offsets for B-frames.
* Picks the best supported H.264 profile and the lowest level that fits.
* Pads odd sizes to the even sizes H.264 needs.
* `bitRate`, `keyFrameInterval`, `acceleration` and an `onFrameEncoded`
  progress callback.
* `isSupported` and `canEncode` to check the browser first.
* Errors as `WebMp4Exception` with a machine-readable `code`.
* Importable on every platform.
