// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:camera_linux/camera_linux.dart';
import 'package:camera_linux/src/messages.g.dart';
import 'package:camera_linux/src/preview.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';

import 'camera_linux_test.mocks.dart';

CameraDescription _camera(CameraLensDirection direction, int sensor) =>
    CameraDescription(
        name: 'Test', lensDirection: direction, sensorOrientation: sensor);

final CameraDescription _phoneBack = _camera(CameraLensDirection.back, 90);
final CameraDescription _phoneFront = _camera(CameraLensDirection.front, 270);
final CameraDescription _laptop = _camera(CameraLensDirection.front, 0);
final CameraDescription _usb = _camera(CameraLensDirection.external, 0);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('previewQuarterTurns', () {
    // The same turns as the plugin gives pictures, in its PictureTurn test.
    void check(CameraDescription camera, List<int> expected) {
      expect(<int>[
        for (final DeviceOrientation screen in <DeviceOrientation>[
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeRight,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
        ])
          previewQuarterTurns(camera, screen),
      ], expected);
    }

    test('turns a phone\'s cameras', () {
      check(_phoneBack, <int>[1, 2, 3, 0]);
      check(_phoneFront, <int>[3, 2, 1, 0]);
    });

    test('does not turn a landscape device held as it is made to be', () {
      check(_laptop, <int>[1, 0, 3, 2]);
    });

    test('never turns an external camera', () {
      check(_usb, <int>[0, 0, 0, 0]);
    });
  });

  group('screenOrientation', () {
    DeviceOrientation screen(
            Orientation view, DeviceOrientation? held, int sensor) =>
        screenOrientation(view: view, held: held, sensorOrientation: sensor);

    test('follows a phone whose screen turns with it', () {
      expect(screen(Orientation.portrait, DeviceOrientation.portraitUp, 90),
          DeviceOrientation.portraitUp);
      expect(screen(Orientation.landscape, DeviceOrientation.landscapeLeft, 90),
          DeviceOrientation.landscapeLeft);
      expect(screen(Orientation.portrait, DeviceOrientation.portraitDown, 90),
          DeviceOrientation.portraitDown);
    });

    test('stays upright on a phone locked to portrait', () {
      expect(screen(Orientation.portrait, DeviceOrientation.landscapeLeft, 90),
          DeviceOrientation.portraitUp);
      expect(screen(Orientation.portrait, null, 270),
          DeviceOrientation.portraitUp);
    });

    test('is not misled by a tall window on a laptop', () {
      expect(screen(Orientation.portrait, null, 0),
          DeviceOrientation.landscapeRight);
      expect(screen(Orientation.portrait, DeviceOrientation.landscapeRight, 0),
          DeviceOrientation.landscapeRight);
    });
  });

  group('With a camera', () {
    late CameraLinux plugin;

    setUp(() {
      final MockCameraApi api = MockCameraApi();
      when(api.create(any, any)).thenAnswer((_) async => 7);
      when(api.initialize(7))
          .thenAnswer((_) async => PlatformSize(width: 1280, height: 720));
      plugin = CameraLinux(api: api);
    });

    Future<int> open(CameraDescription camera) async {
      final int id =
          await plugin.createCameraWithSettings(camera, const MediaSettings());
      await plugin.initializeCamera(id);
      return id;
    }

    Future<void> hold(String orientation) => plugin
        .handleLifecycleCall(MethodCall('deviceOrientation', orientation));

    test('tells how the device is held, landscapeRight until known', () async {
      final List<DeviceOrientation> seen = <DeviceOrientation>[];
      final subscription = plugin
          .onDeviceOrientationChanged()
          .listen((DeviceOrientationChangedEvent e) => seen.add(e.orientation));
      await pumpEventQueue();
      await hold('portraitUp');
      await hold('landscapeLeft');
      await hold('landscapeLeft');
      await pumpEventQueue();
      expect(seen, <DeviceOrientation>[
        DeviceOrientation.landscapeRight,
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
      ]);
      // A later listener gets the one in effect.
      expect((await plugin.onDeviceOrientationChanged().first).orientation,
          DeviceOrientation.landscapeLeft);
      await subscription.cancel();
      await hold('portraitUp');
      await pumpEventQueue();
      expect(seen, hasLength(3));
    });

    test('takes no other call', () {
      expect(plugin.handleLifecycleCall(const MethodCall('other')),
          throwsA(isA<MissingPluginException>()));
    });

    Widget inView(Size view, Widget child) => MediaQuery(
          data: MediaQueryData(size: view),
          child: Directionality(
              textDirection: TextDirection.ltr, child: Center(child: child)),
        );

    testWidgets('turns with the phone and keeps its shape', (tester) async {
      final int id = (await tester.runAsync(() => open(_phoneBack)))!;
      // A box of the wrong shape, as CameraPreview's is with a capture lock.
      final Widget box =
          SizedBox(width: 400, height: 225, child: plugin.buildPreview(id));
      await tester.pumpWidget(inView(const Size(360, 720), box));
      expect(
          tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 1);
      final Rect rect = tester.getRect(find.byType(Texture));
      expect(rect.height, moreOrLessEquals(225));
      expect(rect.width, moreOrLessEquals(225 * 720 / 1280));

      await tester.runAsync(() => hold('landscapeRight'));
      await tester.pumpWidget(inView(const Size(720, 360), box));
      expect(
          tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 2);
      expect(tester.getSize(find.byType(FittedBox)), const Size(400, 225));
    });

    testWidgets('leaves a USB camera on a PC as it was', (tester) async {
      final int id = (await tester.runAsync(() => open(_usb)))!;
      await tester
          .pumpWidget(inView(const Size(360, 720), plugin.buildPreview(id)));
      expect(find.byType(RotatedBox), findsNothing);
      expect(find.byType(FittedBox), findsNothing);
      expect(find.byType(Texture), findsOneWidget);
    });
  });
}
