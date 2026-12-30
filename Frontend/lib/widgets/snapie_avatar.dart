import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

enum SnapieState { idle, happy, thinking, speaking, concerned, wave }

extension SnapieStateAnimation on SnapieState {
  String get animationName => switch (this) {
    SnapieState.idle => 'Idle',
    SnapieState.happy => 'Happy',
    SnapieState.thinking => 'Thinking',
    SnapieState.speaking => 'Speaking',
    SnapieState.concerned => 'Concerned',
    SnapieState.wave => 'Wave',
  };
}

/// Reusable 3D Snapie avatar with a poster fallback when the embedded viewer
/// cannot load the bundled model.
class SnapieAvatar extends StatefulWidget {
  const SnapieAvatar({super.key, this.state = SnapieState.idle, this.size = 72});

  final SnapieState state;
  final double size;

  @override
  State<SnapieAvatar> createState() => _SnapieAvatarState();
}

class _SnapieAvatarState extends State<SnapieAvatar> {
  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: ClipOval(
        child: ModelViewer(
          // The poster is shown only while the model is unavailable/loading;
          // it is not kept underneath the rendered animation.
          src: 'assets/models/snapie.glb',
          poster: 'assets/images/snapie-preview.png',
          alt: 'Snapie - trợ lý AI ExpenseSnap',
          backgroundColor: Colors.transparent,
          cameraControls: false,
          disableZoom: true,
          disablePan: true,
          autoPlay: true,
          animationName: widget.state.animationName,
          animationCrossfadeDuration: 250,
          debugLogging: false,
        ),
      ),
    );
  }
}
