import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:widget_motion_export/widget_motion_export.dart';
import 'package:widget_motion_export_web_mp4/widget_motion_export_web_mp4.dart';

import 'player.dart';

void main() => runApp(
  const MaterialApp(debugShowCheckedModeBanner: false, home: WebMp4Demo()),
);

/// Renders a spinner off-screen and encodes it to MP4 in the browser.
class WebMp4Demo extends StatefulWidget {
  /// Creates the demo.
  const WebMp4Demo({super.key});

  @override
  State<WebMp4Demo> createState() => _WebMp4DemoState();
}

class _WebMp4DemoState extends State<WebMp4Demo> {
  double? _progress;
  Uint8List? _mp4;
  MotionExportController? _controller;
  String _status = WebMp4VideoEncoder.isSupported
      ? 'Tap Export to make a 3 s MP4.'
      : 'This browser has no WebCodecs VideoEncoder.';

  Future<void> _export() async {
    final controller = MotionExportController();
    setState(() {
      _progress = 0;
      _controller = controller;
    });
    final encoder = WebMp4VideoEncoder();
    try {
      final result = await const MotionExporter().exportVideo(
        MotionSource.offscreen(
          (t) => Spinner(turns: t.inMicroseconds / 3e6),
          size: const Size(360, 360),
        ),
        encoder: encoder,
        config: const MotionExportConfig(
          fps: 30,
          duration: Duration(seconds: 3),
          pixelRatio: 2,
          backgroundColor: Color(0xFF101318),
        ),
        onProgress: (p) => setState(() => _progress = p.fraction),
        controller: controller,
      );
      setState(() {
        _mp4 = result.bytes;
        _status =
            '${result.width}x${result.height}, ${result.frameCount} frames, '
            '${(result.bytes.length / 1024).round()} KB, '
            '${encoder.codecUsed}';
      });
    } on MotionExportCancelled {
      setState(() => _status = 'Cancelled.');
    } on WebMp4Exception catch (e) {
      setState(() => _status = 'Could not encode: ${e.message}');
    } finally {
      setState(() {
        _progress = null;
        _controller = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mp4 = _mp4;
    return Scaffold(
      appBar: AppBar(title: const Text('widget_motion_export_web_mp4')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 240,
                child: mp4 == null ? const Spinner(turns: 0.1) : mp4Player(mp4),
              ),
              const SizedBox(height: 24),
              Wrap(
                spacing: 12,
                children: [
                  FilledButton(
                    onPressed:
                        _progress == null && WebMp4VideoEncoder.isSupported
                        ? _export
                        : null,
                    child: const Text('Export MP4'),
                  ),
                  if (_controller != null)
                    OutlinedButton(
                      onPressed: _controller!.cancel,
                      child: const Text('Cancel'),
                    ),
                  if (mp4 != null && _progress == null)
                    OutlinedButton(
                      onPressed: () => downloadMp4(mp4, 'spinner.mp4'),
                      child: const Text('Download'),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (_progress != null) LinearProgressIndicator(value: _progress),
              Text(_status, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

/// A spinner drawn from [turns], so every frame is exact.
class Spinner extends StatelessWidget {
  /// Creates a spinner at [turns] (1 is a full turn).
  const Spinner({super.key, required this.turns});

  /// The rotation, in turns.
  final double turns;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: turns * 2 * math.pi,
    child: const DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(
          colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF), Color(0xFF7C4DFF)],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(28),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFF101318),
          ),
        ),
      ),
    ),
  );
}
