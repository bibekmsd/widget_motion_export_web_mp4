import 'dart:typed_data';

/// One box of an ISO BMFF (MP4) file, for tests.
class Box {
  Box(this.file, this.type, this.start, this.size, this.headerSize);

  /// The whole file.
  final Uint8List file;
  final String type;

  /// Offset of the box header in [file].
  final int start;
  final int size;
  final int headerSize;
  final children = <Box>[];

  int get payloadStart => start + headerSize;
  int get end => start + size;
  Uint8List get payload => Uint8List.sublistView(file, payloadStart, end);
  ByteData get data => ByteData.sublistView(payload);

  /// The payload after a full box's version and flags.
  ByteData get body => ByteData.sublistView(payload, 4);

  int u32(int offset) => data.getUint32(offset);

  /// The child at [path], such as `trak/mdia/mdhd`.
  Box operator [](String path) {
    var box = this;
    for (final type in path.split('/')) {
      box = box.children.firstWhere(
        (b) => b.type == type,
        orElse: () => throw StateError('No $type in ${box.type}'),
      );
    }
    return box;
  }

  bool has(String type) => children.any((b) => b.type == type);

  /// The (count, value) entries of an 'stts' or 'ctts' box.
  List<(int, int)> get runs => [
    for (var i = 0; i < body.getUint32(0); i++)
      (body.getUint32(4 + 8 * i), body.getUint32(8 + 8 * i)),
  ];

  /// The 32-bit entries of an 'stss', 'stco' or similar box.
  List<int> get entries => [
    for (var i = 0; i < body.getUint32(0); i++) body.getUint32(4 + 4 * i),
  ];

  /// The sample sizes of an 'stsz' box.
  List<int> get sampleSizes => [
    for (var i = 0; i < body.getUint32(4); i++) body.getUint32(8 + 4 * i),
  ];
}

const _containers = {'moov', 'trak', 'edts', 'mdia', 'minf', 'dinf', 'stbl'};

/// Where children start inside boxes that have fields before them.
const _childOffsets = {'stsd': 8, 'dref': 8, 'avc1': 78};

/// Parses the boxes of [file] between [start] and [end].
List<Box> readBoxes(Uint8List file, [int start = 0, int? end]) {
  end ??= file.length;
  final data = ByteData.sublistView(file);
  final out = <Box>[];
  var i = start;
  while (i + 8 <= end) {
    var size = data.getUint32(i);
    var header = 8;
    if (size == 1) {
      size = data.getUint32(i + 8) * 0x100000000 + data.getUint32(i + 12);
      header = 16;
    } else if (size == 0) {
      size = end - i;
    }
    if (size < header || i + size > end) {
      throw FormatException('Bad box size $size at $i');
    }
    final box = Box(
      file,
      String.fromCharCodes(file, i + 4, i + 8),
      i,
      size,
      header,
    );
    final childOffset = _containers.contains(box.type)
        ? 0
        : _childOffsets[box.type];
    if (childOffset != null) {
      box.children.addAll(
        readBoxes(file, box.payloadStart + childOffset, box.end),
      );
    }
    out.add(box);
    i += size;
  }
  if (i != end) throw FormatException('Trailing bytes at $i');
  return out;
}

/// The single track's sample table.
Box stbl(List<Box> boxes) =>
    boxes.firstWhere((b) => b.type == 'moov')['trak/mdia/minf/stbl'];
