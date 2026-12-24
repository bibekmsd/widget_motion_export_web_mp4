import 'dart:math' as math;
import 'dart:typed_data';

/// One encoded H.264 access unit, in decode order.
class Mp4Sample {
  /// Creates a sample.
  const Mp4Sample({
    required this.data,
    required this.timestamp,
    required this.isKeyFrame,
    this.duration,
  });

  /// The access unit, as length-prefixed NAL units (the `avc` bitstream
  /// format of WebCodecs).
  final Uint8List data;

  /// Presentation time, in microseconds.
  final int timestamp;

  /// How long the sample is shown, in microseconds, if known.
  final int? duration;

  /// Whether the sample is a sync sample (an IDR picture).
  final bool isKeyFrame;
}

/// The colour description written to the `colr` box, as ISO/IEC 23091-2
/// code points.
class Mp4Colour {
  /// Creates a colour description.
  const Mp4Colour({
    required this.primaries,
    required this.transfer,
    required this.matrix,
    required this.fullRange,
  });

  /// Maps a WebCodecs `VideoColorSpace` to code points, or returns `null`
  /// when none of its fields is known. Unknown fields become 2
  /// (unspecified).
  static Mp4Colour? fromWebCodecs({
    String? primaries,
    String? transfer,
    String? matrix,
    bool? fullRange,
  }) {
    final p = _primaries[primaries];
    final t = _transfers[transfer];
    final m = _matrices[matrix];
    if (p == null && t == null && m == null) return null;
    return Mp4Colour(
      primaries: p ?? 2,
      transfer: t ?? 2,
      matrix: m ?? 2,
      fullRange: fullRange ?? false,
    );
  }

  static const _primaries = {
    'bt709': 1,
    'bt470bg': 5,
    'smpte170m': 6,
    'bt2020': 9,
    'smpte432': 12,
  };
  static const _transfers = {
    'bt709': 1,
    'smpte170m': 6,
    'linear': 8,
    'iec61966-2-1': 13,
    'pq': 16,
    'hlg': 18,
  };
  static const _matrices = {
    'rgb': 0,
    'bt709': 1,
    'bt470bg': 5,
    'smpte170m': 6,
    'bt2020-ncl': 9,
  };

  /// Colour primaries.
  final int primaries;

  /// Transfer characteristics.
  final int transfer;

  /// Matrix coefficients.
  final int matrix;

  /// Whether samples use the full 0-255 range rather than 16-235.
  final bool fullRange;
}

/// A media timescale in which every frame of a [fps] video lasts a whole
/// number of ticks: 90 kHz when it divides evenly, else `fps * 1000`.
int timescaleFor(int fps) => 90000 % fps == 0 ? 90000 : fps * 1000;

/// Writes a single H.264 video track to an MP4 file.
///
/// The file is laid out for progressive playback (`moov` before `mdat`)
/// and starts at time zero whatever the first timestamp. Samples may
/// arrive out of presentation order (B-frames); the muxer then adds
/// composition offsets and an edit list.
class Mp4Muxer {
  /// Creates a muxer for a [width] x [height] track.
  ///
  /// [avcC] is the `AVCDecoderConfigurationRecord`: the WebCodecs
  /// `decoderConfig.description` of the first chunk. [defaultDuration], in
  /// microseconds, is the length of the last sample when it does not say.
  Mp4Muxer({
    required this.width,
    required this.height,
    required this.avcC,
    required this.timescale,
    required this.defaultDuration,
    this.colour,
  }) {
    if (width <= 0 || height <= 0 || width > 0xFFFF || height > 0xFFFF) {
      throw ArgumentError('Invalid size ${width}x$height.');
    }
    if (avcC.length < 7 || avcC[0] != 1) {
      throw ArgumentError.value(
        avcC,
        'avcC',
        'is not an AVCDecoderConfigurationRecord',
      );
    }
    if (timescale <= 0) throw RangeError.value(timescale, 'timescale');
    if (defaultDuration <= 0) {
      throw RangeError.value(defaultDuration, 'defaultDuration');
    }
  }

  /// The coded width.
  final int width;

  /// The coded height.
  final int height;

  /// The `AVCDecoderConfigurationRecord`.
  final Uint8List avcC;

  /// Ticks per second of the media timeline.
  final int timescale;

  /// The length of a sample that does not say, in microseconds.
  final int defaultDuration;

  /// The colour description, if known.
  final Mp4Colour? colour;

  final _samples = <Mp4Sample>[];

  /// The number of samples added so far.
  int get sampleCount => _samples.length;

  /// Adds the next sample in decode order. The first must be a key frame.
  void add(Mp4Sample sample) {
    if (_samples.isEmpty && !sample.isKeyFrame) {
      throw ArgumentError('The first sample must be a key frame.');
    }
    if (sample.timestamp < 0) {
      throw RangeError.value(sample.timestamp, 'timestamp');
    }
    _samples.add(sample);
  }

  int _ticks(int micros) =>
      (micros * timescale + microsPerSecond ~/ 2) ~/ microsPerSecond;

  /// Microseconds per second.
  static const microsPerSecond = 1000000;

  /// Writes the file. The muxer can be finished more than once.
  Uint8List finish() {
    final n = _samples.length;
    if (n == 0) throw StateError('No samples were added.');

    final pts = [for (final s in _samples) _ticks(s.timestamp)];
    final sorted = [...pts]..sort();
    for (var i = 1; i < n; i++) {
      if (sorted[i] == sorted[i - 1]) {
        throw StateError('Two samples share the time ${sorted[i]} ticks.');
      }
    }
    final base = sorted.first;
    final last = _samples[pts.indexOf(sorted.last)];
    final lastDuration = math.max(1, _ticks(last.duration ?? defaultDuration));

    // Decode times reuse the sorted presentation times, so each sample's
    // duration is the gap to the next presentation time.
    final deltas = [
      for (var i = 0; i < n; i++)
        i < n - 1 ? sorted[i + 1] - sorted[i] : lastDuration,
    ];
    var shift = 0;
    for (var i = 0; i < n; i++) {
      shift = math.max(shift, sorted[i] - pts[i]);
    }
    final offsets = [for (var i = 0; i < n; i++) pts[i] + shift - sorted[i]];
    final reordered = shift > 0 || offsets.any((o) => o != 0);
    final duration = sorted.last - base + lastDuration;

    final payload = _samples.fold<int>(0, (sum, s) => sum + s.data.length);
    final largeMdat = payload + 8 > 0xFFFFFFFF;
    final mdatHeader = largeMdat ? 16 : 8;

    final out = _Writer();
    _ftyp(out);
    final ftypSize = out.length;

    // The moov size does not depend on the chunk offset it holds, so one
    // trial write gives the offset of the media data.
    final trial = _Writer();
    _moov(trial, 0, duration, deltas, offsets, reordered, shift);
    final chunkOffset = ftypSize + trial.length + mdatHeader;
    if (chunkOffset > 0xFFFFFFFF) throw StateError('moov too large.');
    _moov(out, chunkOffset, duration, deltas, offsets, reordered, shift);

    if (largeMdat) {
      out
        ..u32(1)
        ..fourcc('mdat')
        ..u64(payload + 16);
    } else {
      out
        ..u32(payload + 8)
        ..fourcc('mdat');
    }
    for (final s in _samples) {
      out.bytes(s.data);
    }
    return out.takeBytes();
  }

  void _ftyp(_Writer w) => w.box('ftyp', () {
    w
      ..fourcc('isom')
      ..u32(0x200);
    for (final brand in const ['isom', 'iso2', 'avc1', 'mp41']) {
      w.fourcc(brand);
    }
  });

  void _moov(
    _Writer w,
    int chunkOffset,
    int duration,
    List<int> deltas,
    List<int> offsets,
    bool reordered,
    int shift,
  ) {
    w.box('moov', () {
      w.fullBox('mvhd', 0, 0, () {
        w
          ..u32(0) // creation time
          ..u32(0) // modification time
          ..u32(timescale)
          ..u32(duration)
          ..u32(0x00010000) // rate 1.0
          ..u16(0x0100) // volume 1.0
          ..zeros(10);
        _matrix(w);
        w
          ..zeros(24)
          ..u32(2); // next track ID
      });
      w.box('trak', () {
        w.fullBox('tkhd', 0, 3, () {
          w
            ..u32(0)
            ..u32(0)
            ..u32(1) // track ID
            ..u32(0)
            ..u32(duration)
            ..zeros(8)
            ..u16(0) // layer
            ..u16(0) // alternate group
            ..u16(0) // volume
            ..u16(0);
          _matrix(w);
          w
            ..u32(width * 65536)
            ..u32(height * 65536);
        });
        if (reordered) {
          w.box('edts', () {
            w.fullBox('elst', 0, 0, () {
              w
                ..u32(1)
                ..u32(duration)
                ..u32(shift)
                ..u16(1)
                ..u16(0);
            });
          });
        }
        w.box('mdia', () {
          w.fullBox('mdhd', 0, 0, () {
            w
              ..u32(0)
              ..u32(0)
              ..u32(timescale)
              ..u32(duration)
              ..u16(0x55C4) // 'und'
              ..u16(0);
          });
          w.fullBox('hdlr', 0, 0, () {
            w
              ..u32(0)
              ..fourcc('vide')
              ..zeros(12)
              ..bytes('VideoHandler'.codeUnits)
              ..u8(0);
          });
          w.box('minf', () {
            w.fullBox('vmhd', 0, 1, () => w.zeros(8));
            w.box('dinf', () {
              w.fullBox('dref', 0, 0, () {
                w
                  ..u32(1)
                  ..fullBox('url ', 0, 1, () {});
              });
            });
            _stbl(w, chunkOffset, deltas, offsets, reordered);
          });
        });
      });
    });
  }

  void _stbl(
    _Writer w,
    int chunkOffset,
    List<int> deltas,
    List<int> offsets,
    bool reordered,
  ) {
    w.box('stbl', () {
      w.fullBox('stsd', 0, 0, () {
        w
          ..u32(1)
          ..box('avc1', () => _avc1(w));
      });
      _runs(w, 'stts', deltas);
      if (reordered) _runs(w, 'ctts', offsets);
      if (_samples.any((s) => !s.isKeyFrame)) {
        final keys = [
          for (var i = 0; i < _samples.length; i++)
            if (_samples[i].isKeyFrame) i + 1,
        ];
        w.fullBox('stss', 0, 0, () {
          w.u32(keys.length);
          keys.forEach(w.u32);
        });
      }
      w.fullBox('stsc', 0, 0, () {
        w
          ..u32(1)
          ..u32(1) // first chunk
          ..u32(_samples.length) // all samples in one chunk
          ..u32(1); // sample description index
      });
      w.fullBox('stsz', 0, 0, () {
        w
          ..u32(0)
          ..u32(_samples.length);
        for (final s in _samples) {
          w.u32(s.data.length);
        }
      });
      w.fullBox('stco', 0, 0, () {
        w
          ..u32(1)
          ..u32(chunkOffset);
      });
    });
  }

  void _avc1(_Writer w) {
    w
      ..zeros(6)
      ..u16(1) // data reference index
      ..zeros(16)
      ..u16(width)
      ..u16(height)
      ..u32(0x00480000) // 72 dpi
      ..u32(0x00480000)
      ..u32(0)
      ..u16(1) // frames per sample
      ..zeros(32) // compressor name
      ..u16(0x0018) // depth
      ..u16(0xFFFF) // pre-defined -1
      ..box('avcC', () => w.bytes(avcC));
    final c = colour;
    if (c != null) {
      w.box('colr', () {
        w
          ..fourcc('nclx')
          ..u16(c.primaries)
          ..u16(c.transfer)
          ..u16(c.matrix)
          ..u8(c.fullRange ? 0x80 : 0);
      });
    }
  }

  /// Writes a run-length table ('stts' or 'ctts') of [values].
  static void _runs(_Writer w, String type, List<int> values) {
    final counts = <int>[];
    final runValues = <int>[];
    for (final v in values) {
      if (runValues.isNotEmpty && runValues.last == v) {
        counts[counts.length - 1]++;
      } else {
        counts.add(1);
        runValues.add(v);
      }
    }
    w.fullBox(type, 0, 0, () {
      w.u32(counts.length);
      for (var i = 0; i < counts.length; i++) {
        w
          ..u32(counts[i])
          ..u32(runValues[i]);
      }
    });
  }

  static void _matrix(_Writer w) {
    for (final v in const [
      0x00010000,
      0,
      0,
      0,
      0x00010000,
      0,
      0,
      0,
      0x40000000,
    ]) {
      w.u32(v);
    }
  }
}

/// A growable big-endian byte writer with ISO BMFF box helpers.
///
/// Avoids the 64-bit `ByteData` accessors, which dart2js does not support.
class _Writer {
  Uint8List _buf = Uint8List(4096);
  late ByteData _data = ByteData.sublistView(_buf);
  int length = 0;

  void _ensure(int n) {
    if (length + n <= _buf.length) return;
    var capacity = _buf.length * 2;
    while (capacity < length + n) {
      capacity *= 2;
    }
    _buf = Uint8List(capacity)..setRange(0, length, _buf);
    _data = ByteData.sublistView(_buf);
  }

  void u8(int v) {
    _ensure(1);
    _data.setUint8(length, v);
    length += 1;
  }

  void u16(int v) {
    _ensure(2);
    _data.setUint16(length, v);
    length += 2;
  }

  void u32(int v) {
    _ensure(4);
    _data.setUint32(length, v);
    length += 4;
  }

  void u64(int v) {
    u32(v ~/ 0x100000000);
    u32(v % 0x100000000);
  }

  void zeros(int n) {
    _ensure(n);
    length += n; // the buffer starts zeroed and is never reused
  }

  void bytes(List<int> b) {
    _ensure(b.length);
    _buf.setRange(length, length + b.length, b);
    length += b.length;
  }

  void fourcc(String s) => bytes(s.codeUnits);

  void box(String type, void Function() body) {
    final start = length;
    u32(0);
    fourcc(type);
    body();
    _data.setUint32(start, length - start);
  }

  void fullBox(String type, int version, int flags, void Function() body) =>
      box(type, () {
        u32(version * 0x1000000 + flags);
        body();
      });

  Uint8List takeBytes() => Uint8List.sublistView(_buf, 0, length);
}
