// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether a camera with this [CameraDescription.sensorOrientation] is mounted
/// sideways, as on a device made to be held in portrait.
bool _isSideways(int sensorOrientation) => sensorOrientation % 180 != 0;

bool _isPortrait(DeviceOrientation orientation) =>
    orientation == DeviceOrientation.portraitUp ||
    orientation == DeviceOrientation.portraitDown;

/// How the screen is turned, from the shape of the [view] and the way the
/// device is [held], null where that is not known.
///
/// The two differ where the screen does not turn with the device, or the view
/// does not fill it. Then a device made for portrait counts as upright, and so
/// does one made for landscape, which is at `landscapeRight` there.
DeviceOrientation screenOrientation({
  required Orientation view,
  required DeviceOrientation? held,
  required int sensorOrientation,
}) {
  if (_isSideways(sensorOrientation)) {
    if (view == Orientation.landscape) {
      return held ?? DeviceOrientation.landscapeRight;
    }
    return held == DeviceOrientation.portraitDown
        ? DeviceOrientation.portraitDown
        : DeviceOrientation.portraitUp;
  }
  if (held != null && _isPortrait(held) == (view == Orientation.portrait)) {
    return held;
  }
  return DeviceOrientation.landscapeRight;
}

/// The clockwise quarter turns that make [camera]'s preview upright on a
/// screen turned to [screen].
///
/// An external camera does not turn with the device. The plugin turns pictures
/// by the same rule.
int previewQuarterTurns(CameraDescription camera, DeviceOrientation screen) {
  if (camera.lensDirection == CameraLensDirection.external) {
    return 0;
  }
  // Clockwise from portrait up.
  final int degrees = switch (screen) {
    DeviceOrientation.portraitUp => 0,
    DeviceOrientation.landscapeRight => 90,
    DeviceOrientation.portraitDown => 180,
    DeviceOrientation.landscapeLeft => 270,
  };
  final bool sideways = _isSideways(camera.sensorOrientation);
  final int sensor = sideways ? camera.sensorOrientation : 0;
  final int device = sideways ? degrees : degrees - 90;
  // A front camera faces the other way, so turning the device turns its
  // pictures the other way.
  final int clockwise = camera.lensDirection == CameraLensDirection.front
      ? sensor - device
      : sensor + device;
  return (clockwise ~/ 90) % 4;
}

/// A camera's preview, turned upright for the screen.
class CameraLinuxPreview extends StatelessWidget {
  /// Creates the preview of [cameraId], whose pictures have [size].
  const CameraLinuxPreview({
    super.key,
    required this.cameraId,
    required this.camera,
    required this.size,
    required this.held,
  });

  /// The camera's texture.
  final int cameraId;

  /// The camera it shows.
  final CameraDescription camera;

  /// The size of the camera's pictures, before they are turned.
  final Size size;

  /// How the device is held, null while that is not known.
  final ValueListenable<DeviceOrientation?> held;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DeviceOrientation?>(
      valueListenable: held,
      builder: (BuildContext context, DeviceOrientation? held, _) {
        final Widget texture = Texture(textureId: cameraId);
        if (held == null &&
            camera.lensDirection == CameraLensDirection.external) {
          return texture;
        }
        final int turns = previewQuarterTurns(
          camera,
          screenOrientation(
            view:
                MediaQuery.maybeOrientationOf(context) ?? Orientation.landscape,
            held: held,
            sensorOrientation: camera.sensorOrientation,
          ),
        );
        // `CameraPreview` shapes its box by how the device is held or the
        // capture is locked, which may not be how the screen is turned. The
        // preview keeps its shape in there.
        final Size turned = turns.isOdd ? size.flipped : size;
        return FittedBox(
          child: SizedBox.fromSize(
            size: turned,
            child: RotatedBox(quarterTurns: turns, child: texture),
          ),
        );
      },
    );
  }
}
