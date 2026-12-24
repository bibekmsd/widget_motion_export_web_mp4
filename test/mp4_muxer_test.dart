import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:widget_motion_export_web_mp4/src/avc_codec.dart';
import 'package:widget_motion_export_web_mp4/src/mp4_muxer.dart';

import 'mp4_reader.dart';

/// A plausible AVCDecoderConfigurationRecord (High profile, level 3.0).
final avcC = Uint8List.fromList([
  1, 0x64, 0x00, 0x1E, 0xFF, 0xE1, 0, 4, 0x67, 0x64, 0x00, 0x1E, //
  1, 0, 2, 0x68, 0xEE,
]);

Mp4Muxer muxer({
  int width = 64,
  int height = 48,
  int fps = 30,
  Mp4Colour? colour,
}) => Mp4Muxer(
  width: width,
  height: height,
  avcC: avcC,
  timescale: timescaleFor(fps),
  defaultDuration: (1e6 / fps).round(),
  colour: colour,
);

/// Sample [i] of a stream: [i] + 1 bytes, each equal to [i].
Mp4Sample sample(int i, int micros, {bool key = false, int? duration}) =>
    Mp4Sample(
      data: Uint8List(i + 1)..fillRange(0, i + 1, i),
      timestamp: micros,
      isKeyFrame: key,
      duration: duration,
    );

/// Frame [i] of a [fps] video, on the microsecond grid the exporter uses.
int at(int i, int fps) => (i * 1e6 / fps).round();

void main() {
  group('Mp4Muxer', () {
    test('writes ftyp, moov, mdat for progressive playback', () {
      final m = muxer();
      for (var i = 0; i < 10; i++) {
        m.add(sample(i, at(i, 30), key: i % 5 == 0));
      }
      final file = m.finish();
      final boxes = readBoxes(file);
      expect(boxes.map((b) => b.type), ['ftyp', 'moov', 'mdat']);

      final ftyp = boxes.first;
      expect(String.fromCharCodes(ftyp.payload, 0, 4), 'isom');

      final moov = boxes[1];
      final mvhd = moov['mvhd'];
      expect(mvhd.body.getUint32(8), 90000); // timescale
      expect(mvhd.body.getUint32(12), 30000); // 10 frames of 3000 ticks
      final tkhd = moov['trak/tkhd'];
      expect(tkhd.payload[3], 3); // enabled, in movie
      expect(tkhd.body.getUint32(72), 64 * 65536);
      expect(tkhd.body.getUint32(76), 48 * 65536);
      expect(moov['trak'].has('edts'), isFalse);
      final mdhd = moov['trak/mdia/mdhd'];
      expect(mdhd.body.getUint32(8), 90000);
      expect(mdhd.body.getUint32(12), 30000);
      expect(
        String.fromCharCodes(moov['trak/mdia/hdlr'].payload, 8, 12),
        'vide',
      );

      final table = stbl(boxes);
      final avc1 = table['stsd/avc1'];
      expect(avc1.data.getUint16(24), 64);
      expect(avc1.data.getUint16(26), 48);
      expect(avc1['avcC'].payload, avcC);
      expect(avc1.has('colr'), isFalse);
      expect(table['stts'].runs, [(10, 3000)]);
      expect(table.has('ctts'), isFalse);
      expect(table['stss'].entries, [1, 6]);
      expect(table['stsz'].sampleSizes, [for (var i = 1; i <= 10; i++) i]);
      expect(table['stsc'].body.getUint32(8), 10); // one chunk of 10

      // The chunk offset points at the first sample in mdat.
      final offset = table['stco'].entries.single;
      final mdat = boxes[2];
      expect(offset, mdat.payloadStart);
      var p = offset;
      for (var i = 0; i < 10; i++) {
        expect(file.sublist(p, p + i + 1), everyElement(i));
        p += i + 1;
      }
      expect(p, file.length);
    });

    test('starts at zero whatever the first timestamp', () {
      final m = muxer()
        ..add(sample(0, 500000, key: true))
        ..add(sample(1, 500000 + at(1, 30)));
      final boxes = readBoxes(m.finish());
      expect(stbl(boxes)['stts'].runs, [(2, 3000)]);
      expect(boxes[1]['mvhd'].body.getUint32(12), 6000);
    });

    test('keeps every frame a whole number of ticks at 7 fps', () {
      expect(timescaleFor(7), 7000);
      final m = muxer(fps: 7);
      for (var i = 0; i < 7; i++) {
        m.add(sample(i, at(i, 7), key: i == 0));
      }
      final boxes = readBoxes(m.finish());
      expect(stbl(boxes)['stts'].runs, [(7, 1000)]);
      expect(boxes[1]['trak/mdia/mdhd'].body.getUint32(8), 7000);
    });

    test('uses the last sample duration when given', () {
      final m = muxer()
        ..add(sample(0, 0, key: true))
        ..add(sample(1, at(1, 30), duration: 100000));
      final boxes = readBoxes(m.finish());
      expect(stbl(boxes)['stts'].runs, [(1, 3000), (1, 9000)]);
    });

    test('omits stss when every sample is a key frame', () {
      final m = muxer()
        ..add(sample(0, 0, key: true))
        ..add(sample(1, at(1, 30), key: true));
      expect(stbl(readBoxes(m.finish())).has('stss'), isFalse);
    });

    test('handles B-frames with ctts and an edit list', () {
      // Decode order I0 P3 B1 B2.
      final m = muxer();
      for (final (i, frame) in [(0, 0), (1, 3), (2, 1), (3, 2)]) {
        m.add(sample(i, at(frame, 30), key: i == 0));
      }
      final boxes = readBoxes(m.finish());
      final table = stbl(boxes);
      expect(table['stts'].runs, [(4, 3000)]);
      // Decode times 0..3 frames; presentation times shifted by 1 frame.
      expect(table['ctts'].runs, [(1, 3000), (1, 9000), (2, 0)]);
      final elst = boxes[1]['trak/edts/elst'];
      expect(elst.body.getUint32(0), 1);
      expect(elst.body.getUint32(4), 12000); // segment duration
      expect(elst.body.getUint32(8), 3000); // media time: the shift
    });

    test('writes colr from the WebCodecs colour space', () {
      final colour = Mp4Colour.fromWebCodecs(
        primaries: 'bt709',
        transfer: 'bt709',
        matrix: 'bt709',
        fullRange: false,
      );
      final m = muxer(colour: colour)..add(sample(0, 0, key: true));
      final colr = stbl(readBoxes(m.finish()))['stsd/avc1/colr'];
      expect(String.fromCharCodes(colr.payload, 0, 4), 'nclx');
      expect(colr.payload.sublist(4), [0, 1, 0, 1, 0, 1, 0]);
    });

    test('can be finished more than once', () {
      final m = muxer()..add(sample(0, 0, key: true));
      expect(m.finish(), m.finish());
      expect(m.sampleCount, 1);
    });

    test('rejects bad input', () {
      expect(() => muxer(width: 0), throwsArgumentError);
      expect(() => muxer(width: 70000), throwsArgumentError);
      expect(
        () => Mp4Muxer(
          width: 2,
          height: 2,
          avcC: Uint8List(3),
          timescale: 90000,
          defaultDuration: 1,
        ),
        throwsArgumentError,
      );
      expect(() => muxer().add(sample(0, 0)), throwsArgumentError);
      expect(() => muxer().add(sample(0, -1, key: true)), throwsRangeError);
      expect(() => muxer().finish(), throwsStateError);
      final dup = muxer()
        ..add(sample(0, 0, key: true))
        ..add(sample(1, 0));
      expect(dup.finish, throwsStateError);
    });
  });

  group('Mp4Colour', () {
    test('maps WebCodecs names to ISO code points', () {
      final c = Mp4Colour.fromWebCodecs(
        primaries: 'bt470bg',
        transfer: 'iec61966-2-1',
        matrix: 'rgb',
        fullRange: true,
      )!;
      expect(
        (c.primaries, c.transfer, c.matrix, c.fullRange),
        (5, 13, 0, true),
      );
    });

    test('marks unknown fields unspecified, or gives null', () {
      final c = Mp4Colour.fromWebCodecs(primaries: 'bt709')!;
      expect(
        (c.primaries, c.transfer, c.matrix, c.fullRange),
        (1, 2, 2, false),
      );
      expect(Mp4Colour.fromWebCodecs(), isNull);
      expect(Mp4Colour.fromWebCodecs(primaries: 'unknown'), isNull);
    });
  });

  group('AVC', () {
    test('picks the lowest level that fits', () {
      expect(avcLevel(300, 300, 30), 0x1E); // 3.0
      expect(avcLevel(1280, 720, 30), 0x1F); // 3.1
      expect(avcLevel(1920, 1080, 30), 0x28); // 4.0
      expect(avcLevel(1920, 1080, 60), 0x2A); // 4.2
      expect(avcLevel(4096, 2160, 30), 0x34); // 5.2
      expect(avcLevel(8192, 8192, 60), 0x34); // too big: the browser decides
    });

    test('tries High, Main, then Constrained Baseline', () {
      expect(avcCodecCandidates(300, 300, 30), [
        'avc1.64001e',
        'avc1.4d001e',
        'avc1.42e01e',
      ]);
    });

    test('scales the default bit rate with the frame', () {
      expect(defaultBitRate(600, 600, 30), 1620000);
      expect(defaultBitRate(16, 16, 1), 250000);
      expect(defaultBitRate(3840, 2160, 60), 20000000);
    });
  });
}
