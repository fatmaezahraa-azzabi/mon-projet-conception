import 'dart:js_interop';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Affiche le flux webcam HTML5 en direct dans le cadre Face ID sur Edge/Chrome.
class FaceCameraPreview extends StatefulWidget {
  const FaceCameraPreview({super.key});

  @override
  State<FaceCameraPreview> createState() => _FaceCameraPreviewState();
}

class _FaceCameraPreviewState extends State<FaceCameraPreview> {
  static int _viewCounter = 0;
  late final String _viewType;
  late final web.HTMLVideoElement _videoElement;
  web.MediaStream? _stream;
  bool _hasVideo = false;

  @override
  void initState() {
    super.initState();
    _viewCounter++;
    _viewType = 'face-id-webcam-$_viewCounter';

    _videoElement = web.document.createElement('video') as web.HTMLVideoElement
      ..autoplay = true
      ..muted = true
      ..setAttribute('playsinline', 'true')
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.objectFit = 'cover'
      ..style.transform = 'scaleX(-1)';

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _videoElement,
    );

    _startCamera();
  }

  Future<void> _startCamera() async {
    try {
      final constraints = web.MediaStreamConstraints(video: true.toJS);
      final stream = await web.window.navigator.mediaDevices
          .getUserMedia(constraints)
          .toDart;
      if (!mounted) {
        _stopStream(stream);
        return;
      }
      _stream = stream;
      _videoElement.srcObject = stream;
      await _videoElement.play().toDart;
      if (mounted) setState(() => _hasVideo = true);
    } catch (_) {
      // Webcam refusée ou absente : on garde l'icône Face ID par défaut
    }
  }

  void _stopStream(web.MediaStream? stream) {
    if (stream == null) return;
    final tracks = stream.getTracks().toDart;
    for (final track in tracks) {
      track.stop();
    }
  }

  @override
  void dispose() {
    _stopStream(_stream);
    _videoElement.srcObject = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasVideo) {
      return const SizedBox.shrink();
    }
    return HtmlElementView(viewType: _viewType);
  }
}
