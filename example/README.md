# widget_motion_export_web_mp4 example

Renders a spinner off-screen with `widget_motion_export`, encodes it to
H.264 MP4 in the browser with `WebMp4VideoEncoder`, then plays it inline
and offers it as a download.

```sh
flutter run -d chrome          # dart2js
flutter run -d chrome --wasm   # dart2wasm
```
