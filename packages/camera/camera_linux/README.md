# Camera Linux Plugin

The Linux implementation of [`camera`][camera].

*Note*: This plugin is under development.
See [missing implementations and limitations](#missing-features-on-the-linux-platform).

## Usage

### Depend on the package

This package is not an [endorsed][endorsed-federated-plugin]
implementation of the [`camera`][camera] plugin, and it is not on pub.dev. In
addition to depending on [`camera`][camera], add `camera_linux` to your
pubspec.yaml:

```yaml
dependencies:
  camera: ^0.11.3+1
  camera_linux:
    git:
      url: https://github.com/toyota-connected/tcna-packages.git
      ref: v3.1.0
      path: packages/camera/camera_linux
```

Once you do, you can use the [`camera`][camera] APIs as you normally would.
`camera` 0.11.3+1 is the first that passes on the error of a camera that has
gone.

### The plugin on the host

The app runs in [ivi-homescreen][ivi-homescreen], built with the
[`camera_pipewire`][camera-pipewire] plugin (`-DBUILD_PLUGIN_CAMERA_PIPEWIRE=ON`).
Use ivi-homescreen-plugins v3.1.0 or later. With an older one the image stream
stays empty, and nothing is logged; there is no zoom, exposure or focus control,
and every camera is taken as a front one.

Which sizes, formats and controls there are depends on the camera; see the
[README of `camera_pipewire`][camera-pipewire].

## What works

- Finding cameras, with their lens direction and sensor orientation. A camera is
  `external` unless libcamera knows where it is, so USB cameras are.
- The preview, in the size of the `ResolutionPreset`, and pausing it.
- Taking a picture.
- Recording a video with or without sound, as MP4 with H.264 and AAC, pausing
  it, and streaming images meanwhile. The plugin needs GStreamer for it, with
  an encoder; without, `startVideoRecording` fails with the error
  `not_implemented` or `recording_failed`. The video is turned the way the
  device was held, or locked, when it started.
- The image stream, from several cameras at once, as I420, NV21 or BGRA.
- Zoom, exposure mode and offset, and focus mode, for cameras that have the
  controls. The exposure offset can be set only while the exposure is locked.
- Flash modes, for back cameras on a device with a flash LED.
- Locking the capture orientation, which turns the pictures.
- Detecting how the device is held, where it has a built-in camera and an
  accelerometer that iio-sensor-proxy knows. Elsewhere
  `value.deviceOrientation` is `landscapeRight`.
- Turning a built-in camera's preview upright for the screen. A screen locked
  to portrait is taken into account, one locked to landscape is not. The
  preview of a front camera is not mirrored.

## Missing features on the Linux platform

- Exposure points and focus points, which throw an `UnsupportedError`.

## Error handling

Camera errors can be listened using the platform's `onCameraError` method.

Listening to errors is important, and in certain situations,
disposing of the camera is the only way to reset the situation.

<!-- Links -->

[camera]: https://pub.dev/packages/camera
[camera-pipewire]: https://github.com/toyota-connected/ivi-homescreen-plugins/blob/v3.0/plugins/camera_pipewire/README.md
[endorsed-federated-plugin]: https://flutter.dev/to/endorsed-federated-plugin
[ivi-homescreen]: https://github.com/toyota-connected/ivi-homescreen
