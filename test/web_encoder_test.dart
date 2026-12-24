@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;
import 'package:widget_motion_export/widget_motion_export.dart';
import 'package:widget_motion_export_web_mp4/widget_motion_export_web_mp4.dart';

import 'mp4_reader.dart';

/// A solid [width] x [height] frame of ([r], [g], [b]).
Uint8List solid(int width, int height, int r, int g, int b) {
  final out = Uint8List(width * height * 4);
  for (var i = 0; i < out.length; i += 4) {
    out
      ..[i] = r
      ..[i + 1] = g
      ..[i + 2] = b
      ..[i + 3] = 255;
  }
  return out;
}

/// Waits for [event] on [target], failing on `error` or after 10 s.
Future<void> next(web.EventTarget target, String event) {
  final done = Completer<void>();
  void ok(web.Event _) => done.isCompleted ? null : done.complete();
  void fail(web.Event _) => done.isCompleted
      ? null
      : done.completeError(StateError('The video failed to load.'));
  target
    ..addEventListener(event, ok.toJS)
    ..addEventListener('error', fail.toJS);
  return done.future.timeout(const Duration(seconds: 10));
}

/// The colour at the centre of [video]'s current frame.
List<int> centre(web.HTMLVideoElement video) {
  final canvas = web.HTMLCanvasElement()
    ..width = video.videoWidth
    ..height = video.videoHeight;
  final ctx = canvas.getContext('2d')! as web.CanvasRenderingContext2D;
  ctx.drawImage(video, 0, 0);
  final p = ctx.getImageData(canvas.width ~/ 2, canvas.height ~/ 2, 1, 1).data;
  return p.toDart.sublist(0, 3);
}

void main() {
  test(
    'encodes an MP4 that the browser plays',
    () async {
      if (!WebMp4VideoEncoder.isSupported ||
          !await WebMp4VideoEncoder.canEncode(width: 96, height: 64)) {
        markTestSkipped('No WebCodecs H.264 encoder in this browser.');
        return;
      }
      // Odd on purpose: padded to 96 x 64. Red for 0.5 s, then blue.
      const w = 95, h = 63;
      final frames = [
        MotionFrame(
          rgba: solid(w, h, 230, 20, 20),
          width: w,
          height: h,
          timestamp: Duration.zero,
          duration: const Duration(milliseconds: 500),
        ),
        MotionFrame(
          rgba: solid(w, h, 20, 20, 230),
          width: w,
          height: h,
          timestamp: const Duration(milliseconds: 500),
          duration: const Duration(milliseconds: 500),
        ),
      ];
      final encoded = <int>[];
      final encoder = WebMp4VideoEncoder(
        keyFrameInterval: const Duration(milliseconds: 500),
        onFrameEncoded: (n, total) => encoded.add(n),
      );
      final result = await const MotionExporter().exportVideo(
        MotionSource.frames(frames),
        encoder: encoder,
        config: const MotionExportConfig(
          fps: 30,
          duration: Duration(seconds: 1),
        ),
      );
      expect(result.mimeType, 'video/mp4');
      expect((encoder.encodedWidth, encoder.encodedHeight), (96, 64));
      expect(encoder.codecUsed, startsWith('avc1.'));
      expect(encoded.last, 30);

      final boxes = readBoxes(result.bytes);
      expect(boxes.map((b) => b.type), ['ftyp', 'moov', 'mdat']);
      final table = stbl(boxes);
      expect(table['stsz'].sampleSizes, hasLength(30));
      expect(table['stss'].entries, [1, 16]);

      final url = web.URL.createObjectURL(
        web.Blob(
          [result.bytes.toJS].toJS,
          web.BlobPropertyBag(type: 'video/mp4'),
        ),
      );
      final video = web.HTMLVideoElement()
        ..muted = true
        ..preload = 'auto';
      try {
        final loaded = next(video, 'loadeddata');
        video.src = url;
        await loaded;
        expect((video.videoWidth, video.videoHeight), (96, 64));
        expect(video.duration, closeTo(1.0, 0.05));

        Future<List<int>> at(double seconds) async {
          final seeked = next(video, 'seeked');
          video.currentTime = seconds;
          await seeked;
          return centre(video);
        }

        final red = await at(0.2);
        final blue = await at(0.8);
        // ignore: avoid_print
        print(
          '${encoder.codecUsed}: ${result.bytes.length} bytes, '
          'red $red, blue $blue',
        );
        expect(red[0], greaterThan(180), reason: 'red at 0.2 s: $red');
        expect(red[2], lessThan(80), reason: 'red at 0.2 s: $red');
        expect(blue[2], greaterThan(180), reason: 'blue at 0.8 s: $blue');
        expect(blue[0], lessThan(80), reason: 'blue at 0.8 s: $blue');
      } finally {
        web.URL.revokeObjectURL(url);
      }
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test('cancel closes the encoder and later calls fail', () async {
    if (!WebMp4VideoEncoder.isSupported ||
        !await WebMp4VideoEncoder.canEncode(width: 64, height: 64)) {
      markTestSkipped('No WebCodecs H.264 encoder in this browser.');
      return;
    }
    final encoder = WebMp4VideoEncoder();
    await encoder.start(width: 64, height: 64, fps: 30, totalFrames: 3);
    await encoder.addFrame(solid(64, 64, 0, 0, 0), Duration.zero);
    await encoder.cancel();
    await encoder.cancel(); // idempotent
    await expectLater(
      encoder.finish(),
      throwsA(
        isA<WebMp4Exception>().having((e) => e.code, 'code', 'cancelled'),
      ),
    );
  });

  test('rejects frames of the wrong size', () async {
    if (!WebMp4VideoEncoder.isSupported ||
        !await WebMp4VideoEncoder.canEncode(width: 64, height: 64)) {
      markTestSkipped('No WebCodecs H.264 encoder in this browser.');
      return;
    }
    final encoder = WebMp4VideoEncoder();
    await encoder.start(width: 64, height: 64, fps: 30, totalFrames: 1);
    await expectLater(
      encoder.addFrame(Uint8List(10), Duration.zero),
      throwsArgumentError,
    );
    await encoder.cancel();
  });
}
