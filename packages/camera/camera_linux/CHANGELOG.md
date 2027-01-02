## Unreleased

* Streams images as NV21 or BGRA if `imageFormatGroup` asks for it. Needs a `camera_pipewire` or `camera` plugin later than v3.1.0; with an older one the images are still I420, and say so. JPEG gives I420 too.
* Records videos, with pausing and with images streamed meanwhile. Needs a `camera_pipewire` later than v3.1.0; with an older one `startVideoRecording` still fails with `not_implemented`.
* Reports how the device is held, for a device with a built-in camera and an accelerometer, and turns the preview upright for the screen. They need a `camera_pipewire` later than v3.1.0; with an older one the orientation stays `landscapeRight`.
* Adds flash modes and the capture orientation lock. They need a `camera_pipewire` later than v3.1.0; with an older one they throw an `UnimplementedError`.

## 0.2.0

* Needs `camera_pipewire` from ivi-homescreen-plugins v3.1.0 for the image stream. With an older one it stays empty.
* Gives each camera an image stream of its own, so two cameras can stream at once.
* Adds zoom.
* Adds exposure mode and offset, and focus mode.
* Takes each camera's lens direction and sensor orientation from the plugin. Every camera was a front camera.
* Lets go of the cameras from before a hot restart.
* Moves the example to `camera` 0.11.3+1. It has a menu for the size, shows when a camera is lost, and can look for cameras again.

## 0.1.0

* Initial release
