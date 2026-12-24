import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

String _url(Uint8List mp4) => web.URL.createObjectURL(
  web.Blob([mp4.toJS].toJS, web.BlobPropertyBag(type: 'video/mp4')),
);

/// A looping `<video>` element playing [mp4].
Widget mp4Player(Uint8List mp4) => HtmlElementView.fromTagName(
  key: ObjectKey(mp4),
  tagName: 'video',
  onElementCreated: (element) {
    final video = element as web.HTMLVideoElement;
    video
      ..src = _url(mp4)
      ..muted = true
      ..loop = true
      ..autoplay = true
      ..controls = true
      ..style.width = '100%'
      ..style.height = '100%';
  },
);

/// Saves [mp4] as [name] through the browser.
void downloadMp4(Uint8List mp4, String name) {
  final url = _url(mp4);
  (web.HTMLAnchorElement()
        ..href = url
        ..download = name)
      .click();
  web.URL.revokeObjectURL(url);
}
