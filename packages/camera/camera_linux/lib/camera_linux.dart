// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:math';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:stream_transform/stream_transform.dart';

import 'src/messages.g.dart';
import 'src/preview.dart';

/// An implementation of [CameraPlatform] for Linux.
class CameraLinux extends CameraPlatform {
  /// Creates a new Linux [CameraPlatform] implementation instance.
  CameraLinux({@visibleForTesting CameraApi? api})
      : _hostApi = api ?? CameraApi();

  /// Registers the Linux implementation of CameraPlatform.
  static void registerWith() {
    CameraPlatform.instance = CameraLinux();
  }

  /// Interface for calling host-side code.
  final CameraApi _hostApi;

  static const MethodChannel _lifecycle =
      MethodChannel('camera_linux/lifecycle');

  /// Tells the plugin, once, that this Dart code has started.  After a hot
  /// restart it disposes of the cameras the code before made.  A plugin from
  /// before this does not know the channel, and nothing changes.
  late final Future<void> _started = () async {
    _lifecycle.setMethodCallHandler(handleLifecycleCall);
    try {
      await _lifecycle.invokeMethod<void>('start');
    } on MissingPluginException {
      // An older plugin.
    }
  }();

  /// How the device is held: null until the plugin tells, which it does for a
  /// built-in camera where there is an accelerometer.
  final ValueNotifier<DeviceOrientation?> _held =
      ValueNotifier<DeviceOrientation?>(null);

  /// Handles the plugin's calls that are not for one camera.
  ///
  /// This is only exposed for test purposes. It shouldn't be used by clients
  /// of the plugin as it may break or change at any time.
  @visibleForTesting
  Future<dynamic> handleLifecycleCall(MethodCall call) async {
    if (call.method != 'deviceOrientation') {
      throw MissingPluginException();
    }
    _held.value = DeviceOrientation.values.asNameMap()[call.arguments];
  }

  /// The cameras made, by id, for turning their previews.
  final Map<int, CameraDescription> _cameras = <int, CameraDescription>{};

  /// The size of each initialized camera's pictures.
  final Map<int, Size> _sizes = <int, Size>{};

  /// The format each camera was initialized to stream images in, by camera id.
  final Map<int, ImageFormatGroup> _imageFormats = <int, ImageFormatGroup>{};

  /// The images streamed while a camera records, by camera id.
  final Map<int, StreamSubscription<CameraImageData>> _recordedImages =
      <int, StreamSubscription<CameraImageData>>{};

  /// Camera specific method channels to allow communicating with specific cameras.
  final Map<int, MethodChannel> _cameraChannels = <int, MethodChannel>{};

  /// The controller that broadcasts events coming from handleCameraMethodCall
  ///
  /// It is a `broadcast` because multiple controllers will connect to
  /// different stream views of this Controller.
  /// This is only exposed for test purposes. It shouldn't be used by clients of
  /// the plugin as it may break or change at any time.
  @visibleForTesting
  final StreamController<CameraEvent> cameraEventStreamController =
      StreamController<CameraEvent>.broadcast();

  /// Returns a stream of camera events for the given [cameraId].
  Stream<CameraEvent> _cameraEvents(int cameraId) =>
      cameraEventStreamController.stream
          .where((CameraEvent event) => event.cameraId == cameraId);

  @override
  bool supportsImageStreaming() => true;

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int cameraId, {
    CameraImageStreamOptions? options,
  }) {
    // Each camera has a channel of its own, so cameras can stream at once.
    return EventChannel('camera_linux/image_stream/$cameraId')
        .receiveBroadcastStream(_imageStreamArguments(cameraId))
        .map<CameraImageData>(_decodeCameraImageData);
  }

  /// What the image stream is listened to with.
  ///
  /// A plugin from before image formats ignores it and sends I420, as it does
  /// for the formats that are not named here.
  Map<String, String>? _imageStreamArguments(int cameraId) {
    return switch (_imageFormats[cameraId]) {
      ImageFormatGroup.nv21 => <String, String>{'imageFormat': 'nv21'},
      ImageFormatGroup.bgra8888 => <String, String>{'imageFormat': 'bgra8888'},
      _ => null,
    };
  }

  CameraImageData _decodeCameraImageData(dynamic event) {
    final dataMap = Map<String, Object?>.from(event as Map);

    final width = dataMap['width'] as int;
    final height = dataMap['height'] as int;
    final rawFormat = (dataMap['raw'] as String?) ?? 'I420';
    final formatGroup = _parseGroup(dataMap['formatGroup'] as String?);
    final planes = [
      for (final planeMap in (dataMap['planes'] as List).cast<Map>())
        CameraImagePlane(
          bytes: planeMap['bytes'] as Uint8List,
          bytesPerRow: planeMap['bytesPerRow'] as int,
        ),
    ];

    return CameraImageData(
      format: CameraImageFormat(formatGroup, raw: rawFormat),
      width: width,
      height: height,
      planes: planes,
    );
  }

  ImageFormatGroup _parseGroup(String? s) {
    switch (s?.toLowerCase()) {
      case 'bgra8888':
        return ImageFormatGroup.bgra8888;
      case 'nv21':
        return ImageFormatGroup.nv21;
      // Treat all 4:2:0 variants as yuv420 in the *group*:
      case 'yuv420':
      case 'i420':
      case 'nv12':
      case 'yv12':
        return ImageFormatGroup.yuv420;
      default:
        return ImageFormatGroup.yuv420; // safe default
    }
  }

  @override
  Future<List<CameraDescription>> availableCameras() async {
    await _started;
    try {
      final List<Object?> cameras;
      try {
        cameras = await _hostApi.getCameraDescriptions();
      } on PlatformException catch (e) {
        if (e.code != 'channel-error') {
          rethrow;
        }
        // A plugin from before getCameraDescriptions gives only names.
        return await _camerasByName();
      }
      // The native code always gives maps, with a name in each.
      return cameras.map((Object? entry) {
        final Map<Object?, Object?> camera = entry! as Map<Object?, Object?>;
        return CameraDescription(
          name: camera['name']! as String,
          lensDirection: _lensDirection(camera['lensDirection']),
          sensorOrientation: camera['sensorOrientation'] as int? ?? 0,
        );
      }).toList();
    } on PlatformException catch (e) {
      throw CameraException(e.code, e.message);
    }
  }

  Future<List<CameraDescription>> _camerasByName() async {
    final List<String?> cameras = await _hostApi.getAvailableCameras();
    return cameras.map((String? cameraName) {
      return CameraDescription(
        name: cameraName!,
        // That plugin does not say.
        lensDirection: CameraLensDirection.front,
        sensorOrientation: 0,
      );
    }).toList();
  }

  static CameraLensDirection _lensDirection(Object? name) {
    switch (name) {
      case 'front':
        return CameraLensDirection.front;
      case 'back':
        return CameraLensDirection.back;
      default:
        return CameraLensDirection.external;
    }
  }

  @override
  Future<int> createCamera(
    CameraDescription cameraDescription,
    ResolutionPreset? resolutionPreset, {
    bool enableAudio = false,
  }) =>
      createCameraWithSettings(
          cameraDescription,
          MediaSettings(
            resolutionPreset: resolutionPreset,
            enableAudio: enableAudio,
          ));

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings? mediaSettings,
  ) async {
    await _started;
    try {
      // If resolutionPreset is not specified, plugin selects the highest resolution possible.
      final int cameraId = await _hostApi.create(
          cameraDescription.name, _pigeonMediaSettings(mediaSettings));
      _cameras[cameraId] = cameraDescription;
      return cameraId;
    } on PlatformException catch (e) {
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    _imageFormats[cameraId] = imageFormatGroup;

    /// Creates channel for camera events.
    _cameraChannels.putIfAbsent(cameraId, () {
      final MethodChannel channel =
          MethodChannel('plugins.flutter.io/camera_linux/camera$cameraId');
      channel.setMethodCallHandler(
        (MethodCall call) => handleCameraMethodCall(call, cameraId),
      );
      return channel;
    });

    final PlatformSize reply;
    try {
      reply = await _hostApi.initialize(cameraId);
    } on PlatformException catch (e) {
      throw CameraException(e.code, e.message);
    }

    _sizes[cameraId] = Size(reply.width, reply.height);
    cameraEventStreamController.add(
      CameraInitializedEvent(
        cameraId,
        reply.width,
        reply.height,
        ExposureMode.auto,
        false,
        FocusMode.auto,
        false,
      ),
    );
  }

  @override
  Future<void> dispose(int cameraId) async {
    await _recordedImages.remove(cameraId)?.cancel();
    _imageFormats.remove(cameraId);
    await _hostApi.dispose(cameraId);
    _cameras.remove(cameraId);
    _sizes.remove(cameraId);

    // Destroy method channel after camera is disposed to be able to handle last messages.
    if (_cameraChannels.containsKey(cameraId)) {
      final MethodChannel? cameraChannel = _cameraChannels[cameraId];
      cameraChannel?.setMethodCallHandler(null);
      _cameraChannels.remove(cameraId);
    }
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) {
    return _cameraEvents(cameraId).whereType<CameraInitializedEvent>();
  }

  @override
  Stream<CameraResolutionChangedEvent> onCameraResolutionChanged(int cameraId) {
    /// Linux API does not automatically change the camera's resolution
    /// during capture so these events are never send from the platform.
    /// Support for changing resolution should be implemented, if support for
    /// requesting resolution change is added to camera platform interface.
    return const Stream<CameraResolutionChangedEvent>.empty();
  }

  @override
  Stream<CameraClosingEvent> onCameraClosing(int cameraId) {
    return _cameraEvents(cameraId).whereType<CameraClosingEvent>();
  }

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) {
    return _cameraEvents(cameraId).whereType<CameraErrorEvent>();
  }

  @override
  Stream<VideoRecordedEvent> onVideoRecordedEvent(int cameraId) {
    return _cameraEvents(cameraId).whereType<VideoRecordedEvent>();
  }

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() {
    return Stream<DeviceOrientationChangedEvent>.multi(
      (MultiStreamController<DeviceOrientationChangedEvent> controller) {
        // Landscape where it is not known, as the camera package takes
        // portraitUp by default.
        void send() => controller.add(DeviceOrientationChangedEvent(
            _held.value ?? DeviceOrientation.landscapeRight));
        send();
        _held.addListener(send);
        controller.onCancel = () => _held.removeListener(send);
      },
      isBroadcast: true,
    );
  }

  @override
  Future<void> lockCaptureOrientation(
    int cameraId,
    DeviceOrientation orientation,
  ) async {
    try {
      await _hostApi.lockCaptureOrientation(cameraId, orientation.name);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        // A plugin from before flash and capture orientation.
        throw UnimplementedError(
            'lockCaptureOrientation() is not implemented.');
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> unlockCaptureOrientation(int cameraId) async {
    try {
      await _hostApi.unlockCaptureOrientation(cameraId);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        // A plugin from before flash and capture orientation.
        throw UnimplementedError(
            'unlockCaptureOrientation() is not implemented.');
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<XFile> takePicture(int cameraId) async {
    final String path = await _hostApi.takePicture(cameraId);

    return XFile(path);
  }

  @override
  Future<void> prepareForVideoRecording() async {
    // No-op.
  }

  @override
  Future<void> startVideoRecording(int cameraId,
      {Duration? maxVideoDuration}) async {
    // Ignore maxVideoDuration, as it is unimplemented and deprecated.
    return startVideoCapturing(VideoCaptureOptions(cameraId));
  }

  @override
  Future<void> startVideoCapturing(VideoCaptureOptions options) async {
    final int cameraId = options.cameraId;
    await _hostApi.startVideoRecording(cameraId);

    final void Function(CameraImageData image)? callback =
        options.streamCallback;
    if (callback != null) {
      await _recordedImages.remove(cameraId)?.cancel();
      _recordedImages[cameraId] =
          onStreamedFrameAvailable(cameraId, options: options.streamOptions)
              .listen(callback);
    }
  }

  @override
  Future<XFile> stopVideoRecording(int cameraId) async {
    await _recordedImages.remove(cameraId)?.cancel();
    final String path = await _hostApi.stopVideoRecording(cameraId);

    return XFile(path);
  }

  @override
  Future<void> pauseVideoRecording(int cameraId) async {
    try {
      await _hostApi.pauseVideoRecording(cameraId);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        // A plugin from before video recording.
        throw UnimplementedError('pauseVideoRecording() is not implemented.');
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> resumeVideoRecording(int cameraId) async {
    try {
      await _hostApi.resumeVideoRecording(cameraId);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        // A plugin from before video recording.
        throw UnimplementedError('resumeVideoRecording() is not implemented.');
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {
    try {
      await _hostApi.setFlashMode(cameraId, mode.name);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        // A plugin from before flash and capture orientation.
        throw UnimplementedError('setFlashMode() is not implemented.');
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> setExposureMode(int cameraId, ExposureMode mode) async {
    try {
      await _hostApi.setExposureLocked(cameraId, mode == ExposureMode.locked);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        // A plugin from before exposure control.
        throw UnimplementedError('setExposureMode() is not implemented.');
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> setExposurePoint(int cameraId, Point<double>? point) async {
    assert(point == null || point.x >= 0 && point.x <= 1);
    assert(point == null || point.y >= 0 && point.y <= 1);

    throw UnsupportedError('setExposurePoint() is not implemented.');
  }

  @override
  Future<double> getMinExposureOffset(int cameraId) async {
    try {
      return await _hostApi.getMinExposureOffset(cameraId);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        return 0.0;
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<double> getMaxExposureOffset(int cameraId) async {
    try {
      return await _hostApi.getMaxExposureOffset(cameraId);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        return 0.0;
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<double> getExposureOffsetStepSize(int cameraId) async {
    try {
      return await _hostApi.getExposureOffsetStepSize(cameraId);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        return 0.0;
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<double> setExposureOffset(int cameraId, double offset) async {
    try {
      return await _hostApi.setExposureOffset(cameraId, offset);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        throw UnimplementedError('setExposureOffset() is not implemented.');
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> setFocusMode(int cameraId, FocusMode mode) async {
    try {
      await _hostApi.setFocusLocked(cameraId, mode == FocusMode.locked);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        throw UnimplementedError('setFocusMode() is not implemented.');
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> setFocusPoint(int cameraId, Point<double>? point) async {
    assert(point == null || point.x >= 0 && point.x <= 1);
    assert(point == null || point.y >= 0 && point.y <= 1);

    throw UnsupportedError('setFocusPoint() is not implemented.');
  }

  @override
  Future<double> getMinZoomLevel(int cameraId) async {
    try {
      return await _hostApi.getMinZoomLevel(cameraId);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        // A plugin from before zoom: none.
        return 1.0;
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<double> getMaxZoomLevel(int cameraId) async {
    try {
      return await _hostApi.getMaxZoomLevel(cameraId);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        return 1.0;
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> setZoomLevel(int cameraId, double zoom) async {
    try {
      await _hostApi.setZoomLevel(cameraId, zoom);
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') {
        throw UnimplementedError('setZoomLevel() is not implemented.');
      }
      throw CameraException(e.code, e.message);
    }
  }

  @override
  Future<void> pausePreview(int cameraId) async {
    await _hostApi.pausePreview(cameraId);
  }

  @override
  Future<void> resumePreview(int cameraId) async {
    await _hostApi.resumePreview(cameraId);
  }

  @override
  Widget buildPreview(int cameraId) {
    final CameraDescription? camera = _cameras[cameraId];
    final Size? size = _sizes[cameraId];
    if (camera == null || size == null) {
      return Texture(textureId: cameraId);
    }
    return CameraLinuxPreview(
        cameraId: cameraId, camera: camera, size: size, held: _held);
  }

  /// Converts messages received from the native platform into camera events.
  ///
  /// This is only exposed for test purposes. It shouldn't be used by clients
  /// of the plugin as it may break or change at any time.
  @visibleForTesting
  Future<dynamic> handleCameraMethodCall(MethodCall call, int cameraId) async {
    switch (call.method) {
      case 'camera_closing':
        cameraEventStreamController.add(
          CameraClosingEvent(
            cameraId,
          ),
        );
      case 'error':
        final Map<String, Object?> arguments =
            (call.arguments as Map<Object?, Object?>).cast<String, Object?>();
        cameraEventStreamController.add(
          CameraErrorEvent(
            cameraId,
            arguments['description']! as String,
          ),
        );
      default:
        throw UnimplementedError();
    }
  }

  /// Returns a [MediaSettings]'s Pigeon representation.
  PlatformMediaSettings _pigeonMediaSettings(MediaSettings? settings) {
    return PlatformMediaSettings(
      resolutionPreset: _pigeonResolutionPreset(settings?.resolutionPreset),
      enableAudio: settings?.enableAudio ?? true,
      framesPerSecond: settings?.fps,
      videoBitrate: settings?.videoBitrate,
      audioBitrate: settings?.audioBitrate,
    );
  }

  /// Returns a [ResolutionPreset]'s Pigeon representation.
  PlatformResolutionPreset _pigeonResolutionPreset(
      ResolutionPreset? resolutionPreset) {
    if (resolutionPreset == null) {
      // Provide a default if one isn't provided, since the native side needs
      // to set something.
      return PlatformResolutionPreset.max;
    }
    switch (resolutionPreset) {
      case ResolutionPreset.max:
        return PlatformResolutionPreset.max;
      case ResolutionPreset.ultraHigh:
        return PlatformResolutionPreset.ultraHigh;
      case ResolutionPreset.veryHigh:
        return PlatformResolutionPreset.veryHigh;
      case ResolutionPreset.high:
        return PlatformResolutionPreset.high;
      case ResolutionPreset.medium:
        return PlatformResolutionPreset.medium;
      case ResolutionPreset.low:
        return PlatformResolutionPreset.low;
    }
    // The enum comes from a different package, which could get a new value at
    // any time, so provide a fallback that ensures this won't break when used
    // with a version that contains new values. This is deliberately outside
    // the switch rather than a `default` so that the linter will flag the
    // switch as needing an update.
    // ignore: dead_code
    return PlatformResolutionPreset.max;
  }
}
