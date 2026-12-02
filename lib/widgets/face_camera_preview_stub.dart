import 'package:flutter/material.dart';

/// Fallback non-Web (Android/iOS utilisent la biométrie native local_auth)
class FaceCameraPreview extends StatelessWidget {
  const FaceCameraPreview({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}
