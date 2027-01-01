// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(PigeonOptions(
  dartOut: 'lib/src/messages.g.dart',
  cppOptions: CppOptions(namespace: 'camera_plugin'),
  cppHeaderOut: 'linux_cpp/messages.g.h',
  cppSourceOut: 'linux_cpp/messages.g.cpp',
  copyrightHeader: 'pigeons/copyright.txt',
))

/// Pigeon version of platform interface's ResolutionPreset.
enum PlatformResolutionPreset { low, medium, high, veryHigh, ultraHigh, max }

/// Pigeon version of MediaSettings.
class PlatformMediaSettings {
  PlatformMediaSettings({
    required this.resolutionPreset,
    required this.framesPerSecond,
    required this.videoBitrate,
    required this.audioBitrate,
    required this.enableAudio,
  });

  final PlatformResolutionPreset resolutionPreset;
  final int? framesPerSecond;
  final int? videoBitrate;
  final int? audioBitrate;
  final bool enableAudio;
}

/// A representation of a size from the native camera APIs.
class PlatformSize {
  PlatformSize({required this.width, required this.height});

  final double width;
  final double height;
}

@HostApi()
abstract class CameraApi {
  /// Returns the names of all of the available capture devices.
  List<String> getAvailableCameras();

  /// Returns all of the available capture devices, each as a map of `name`,
  /// `lensDirection` (`front`, `back` or `external`) and `sensorOrientation`
  /// (degrees).  Maps rather than a class, which would change the codec's ids
  /// for the types there already, and so what older plugins can read; and
  /// `Object` rather than `Map`, which this Pigeon casts to a map type the
  /// codec does not give.
  List<Object> getCameraDescriptions();

  /// Creates a camera instance for the given device name and settings.
  @async
  int create(String cameraName, PlatformMediaSettings settings);

  /// Initializes a camera, and returns the size of its preview.
  @async
  PlatformSize initialize(int cameraId);

  /// Disposes a camera that is no longer in use.
  void dispose(int cameraId);

  /// Takes a picture with the given camera, and returns the path to the
  /// resulting file.
  @async
  String takePicture(int cameraId);

  /// Starts recording video with the given camera.
  @async
  void startVideoRecording(int cameraId);

  /// Finishes recording video with the given camera, and returns the path to
  /// the resulting file.
  @async
  String stopVideoRecording(int cameraId);

  /// Starts the preview stream for the given camera.
  @async
  void pausePreview(int cameraId);

  /// Resumes the preview stream for the given camera.
  @async
  void resumePreview(int cameraId);

  /// The least zoom level the given camera takes: 1.0, no zoom.
  double getMinZoomLevel(int cameraId);

  /// The most zoom level the given camera takes: 1.0 if it has no zoom.
  double getMaxZoomLevel(int cameraId);

  /// Zooms the given camera to a level from getMinZoomLevel to
  /// getMaxZoomLevel.
  void setZoomLevel(int cameraId, double zoom);

  /// Lets the given camera choose its exposure, or keeps the one it has.
  void setExposureLocked(int cameraId, bool locked);

  /// The least exposure offset the given camera takes, in EV: 0.0 if it
  /// takes none.
  double getMinExposureOffset(int cameraId);

  /// The most exposure offset the given camera takes, in EV: 0.0 if it takes
  /// none.
  double getMaxExposureOffset(int cameraId);

  /// The step between the given camera's exposure offsets, in EV: 0.0 if it
  /// takes none.
  double getExposureOffsetStepSize(int cameraId);

  /// Sets the given camera's exposure offset, in EV, and gives the offset set:
  /// the nearest step.
  double setExposureOffset(int cameraId, double offset);

  /// Lets the given camera focus by itself, or keeps the focus it has.
  void setFocusLocked(int cameraId, bool locked);

  /// Turns the given camera's pictures as for a device held in an
  /// orientation, by the name of its DeviceOrientation, whatever way it is
  /// held.  A String rather than an enum, which would change the codec's ids.
  void lockCaptureOrientation(int cameraId, String orientation);

  /// Turns the given camera's pictures the way the device is held again.
  void unlockCaptureOrientation(int cameraId);

  /// Sets the given camera's flash, by the name of its FlashMode.
  void setFlashMode(int cameraId, String mode);

  /// Leaves out of the given camera's video what comes until it is resumed.
  void pauseVideoRecording(int cameraId);

  /// Goes on with the given camera's video after a pause.
  void resumeVideoRecording(int cameraId);
}
