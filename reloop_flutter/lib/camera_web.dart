import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'transfer_qr.dart';

Widget transferCamera(ValueChanged<String> onRead) => _Camera(onRead);

class _Camera extends StatefulWidget {
  const _Camera(this.onRead);
  final ValueChanged<String> onRead;
  @override
  State<_Camera> createState() => _CameraState();
}

class _CameraState extends State<_Camera> {
  Timer? timer;
  web.MediaStream? stream;
  String? error;
  void stop() {
    timer?.cancel();
    for (final track
        in stream?.getTracks().toDart ?? <web.MediaStreamTrack>[]) {
      track.stop();
    }
    stream = null;
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  void fail() {
    stop();
    if (mounted) {
      setState(
        () => error = 'Camera unavailable. Allow camera access or enter the eight-character code.',
      );
    }
  }

  Future<void> start(Object element) async {
    final video = element as web.HTMLVideoElement;
    video
      ..muted = true
      ..autoplay = true
      ..playsInline = true;
    video.style
      ..objectFit = 'cover'
      ..pointerEvents = 'none'
      ..width = '100%'
      ..height = '100%';
    try {
      stream = await web.window.navigator.mediaDevices
          .getUserMedia(
            web.MediaStreamConstraints(
              audio: false.toJS,
              video: {
                'facingMode': {'ideal': 'environment'},
              }.jsify()!,
            ),
          )
          .toDart;
      if (!mounted) {
        stop();
        return;
      }
      video.srcObject = stream;
      await video.play().toDart;
      if (!mounted) {
        stop();
        return;
      }
      const size = 384;
      final canvas = web.HTMLCanvasElement()
        ..width = size
        ..height = size;
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
      timer = Timer.periodic(const Duration(milliseconds: 320), (_) {
        try {
          final w = video.videoWidth,
              h = video.videoHeight,
              side = math.min(w, h);
          if (side == 0) return;
          ctx.drawImage(
            video,
            (w - side) / 2,
            (h - side) / 2,
            side,
            side,
            0,
            0,
            size,
            size,
          );
          final rgba = ctx.getImageData(0, 0, size, size).data.toDart;
          final code = decodeFrame(
            size,
            rgba.buffer.asInt32List(rgba.offsetInBytes, size * size),
          );
          if (code != null && mounted) {
            stop();
            widget.onRead(code);
          }
        } catch (_) {
          fail();
        }
      });
    } catch (_) {
      fail();
    }
  }

  @override
  Widget build(BuildContext context) => error == null
      ? AspectRatio(
          aspectRatio: 1,
          child: HtmlElementView.fromTagName(
            tagName: 'video',
            onElementCreated: start,
          ),
        )
      : Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        );
}
