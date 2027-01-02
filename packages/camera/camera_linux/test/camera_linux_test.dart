// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:async/async.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:camera_linux/camera_linux.dart';
import 'package:camera_linux/src/messages.g.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'camera_linux_test.mocks.dart';

@GenerateNiceMocks(<MockSpec<Object>>[MockSpec<CameraApi>()])
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('$CameraLinux()', () {
    test('registered instance', () {
      CameraLinux.registerWith();
      expect(CameraPlatform.instance, isA<CameraLinux>());
    });

    group('Creation, Initialization & Disposal Tests', () {
      test('Should send creation data and receive back a camera id', () async {
        // Arrange
        final MockCameraApi mockApi = MockCameraApi();
        when(mockApi.create(any, any)).thenAnswer((_) async => 1);
        final CameraLinux plugin = CameraLinux(api: mockApi);
        const String cameraName = 'Test';

        // Act
        final int cameraId = await plugin.createCameraWithSettings(
          const CameraDescription(
              name: cameraName,
              lensDirection: CameraLensDirection.front,
              sensorOrientation: 0),
          const MediaSettings(
            resolutionPreset: ResolutionPreset.low,
            fps: 15,
            videoBitrate: 200000,
            audioBitrate: 32000,
          ),
        );

        // Assert
        final VerificationResult verification =
            verify(mockApi.create(captureAny, captureAny));
        expect(verification.captured[0], cameraName);
        final PlatformMediaSettings? settings =
            verification.captured[1] as PlatformMediaSettings?;
        expect(settings, isNotNull);
        expect(settings?.resolutionPreset, PlatformResolutionPreset.low);
        expect(cameraId, 1);
      });

      test(
          'Should throw CameraException when create throws a PlatformException',
          () {
        // Arrange
        const String exceptionCode = 'TESTING_ERROR_CODE';
        const String exceptionMessage =
            'Mock error message used during testing.';
        final MockCameraApi mockApi = MockCameraApi();
        when(mockApi.create(any, any)).thenAnswer((_) async {
          throw PlatformException(
              code: exceptionCode, message: exceptionMessage);
        });
        final CameraLinux camera = CameraLinux(api: mockApi);

        // Act
        expect(
          () => camera.createCamera(
            const CameraDescription(
              name: 'Test',
              lensDirection: CameraLensDirection.back,
              sensorOrientation: 0,
            ),
            ResolutionPreset.high,
          ),
          throwsA(
            isA<CameraException>()
                .having((CameraException e) => e.code, 'code', exceptionCode)
                .having((CameraException e) => e.description, 'description',
                    exceptionMessage),
          ),
        );
      });

      test(
        'Should throw CameraException when initialize throws a PlatformException',
        () {
          // Arrange
          const String exceptionCode = 'TESTING_ERROR_CODE';
          const String exceptionMessage =
              'Mock error message used during testing.';
          final MockCameraApi mockApi = MockCameraApi();
          when(mockApi.initialize(any)).thenAnswer((_) async {
            throw PlatformException(
                code: exceptionCode, message: exceptionMessage);
          });
          final CameraLinux plugin = CameraLinux(api: mockApi);

          // Act
          expect(
            () => plugin.initializeCamera(0),
            throwsA(
              isA<CameraException>()
                  .having((CameraException e) => e.code, 'code',
                      'TESTING_ERROR_CODE')
                  .having(
                    (CameraException e) => e.description,
                    'description',
                    'Mock error message used during testing.',
                  ),
            ),
          );
        },
      );

      test('Should send initialization data', () async {
        // Arrange
        final MockCameraApi mockApi = MockCameraApi();
        when(mockApi.initialize(any))
            .thenAnswer((_) async => PlatformSize(width: 1920, height: 1080));
        final CameraLinux plugin = CameraLinux(api: mockApi);
        final int cameraId = await plugin.createCameraWithSettings(
          const CameraDescription(
            name: 'Test',
            lensDirection: CameraLensDirection.back,
            sensorOrientation: 0,
          ),
          const MediaSettings(
            resolutionPreset: ResolutionPreset.low,
            fps: 15,
            videoBitrate: 200000,
            audioBitrate: 32000,
            enableAudio: true,
          ),
        );

        // Act
        await plugin.initializeCamera(cameraId);

        // Assert
        final VerificationResult verification =
            verify(mockApi.initialize(captureAny));
        expect(verification.captured[0], cameraId);
      });

      test('Should send a disposal call on dispose', () async {
        // Arrange
        final MockCameraApi mockApi = MockCameraApi();
        when(mockApi.initialize(any))
            .thenAnswer((_) async => PlatformSize(width: 1920, height: 1080));
        final CameraLinux plugin = CameraLinux(api: mockApi);
        final int cameraId = await plugin.createCameraWithSettings(
          const CameraDescription(
            name: 'Test',
            lensDirection: CameraLensDirection.back,
            sensorOrientation: 0,
          ),
          const MediaSettings(
            resolutionPreset: ResolutionPreset.low,
            fps: 15,
            videoBitrate: 200000,
            audioBitrate: 32000,
            enableAudio: true,
          ),
        );
        await plugin.initializeCamera(cameraId);

        // Act
        await plugin.dispose(cameraId);

        // Assert
        final VerificationResult verification =
            verify(mockApi.dispose(captureAny));
        expect(verification.captured[0], cameraId);
      });
    });

    group('Event Tests', () {
      late CameraLinux plugin;
      late int cameraId;
      setUp(() async {
        final MockCameraApi mockApi = MockCameraApi();
        when(mockApi.create(any, any)).thenAnswer((_) async => 1);
        when(mockApi.initialize(any))
            .thenAnswer((_) async => PlatformSize(width: 1920, height: 1080));
        plugin = CameraLinux(api: mockApi);
        cameraId = await plugin.createCameraWithSettings(
          const CameraDescription(
            name: 'Test',
            lensDirection: CameraLensDirection.back,
            sensorOrientation: 0,
          ),
          const MediaSettings(
            resolutionPreset: ResolutionPreset.low,
            fps: 15,
            videoBitrate: 200000,
            audioBitrate: 32000,
            enableAudio: true,
          ),
        );
        await plugin.initializeCamera(cameraId);
      });

      test('Should receive camera closing events', () async {
        // Act
        final Stream<CameraClosingEvent> eventStream =
            plugin.onCameraClosing(cameraId);
        final StreamQueue<CameraClosingEvent> streamQueue =
            StreamQueue<CameraClosingEvent>(eventStream);

        // Emit test events
        final CameraClosingEvent event = CameraClosingEvent(cameraId);
        await plugin.handleCameraMethodCall(
            MethodCall('camera_closing', event.toJson()), cameraId);
        await plugin.handleCameraMethodCall(
            MethodCall('camera_closing', event.toJson()), cameraId);
        await plugin.handleCameraMethodCall(
            MethodCall('camera_closing', event.toJson()), cameraId);

        // Assert
        expect(await streamQueue.next, event);
        expect(await streamQueue.next, event);
        expect(await streamQueue.next, event);

        // Clean up
        await streamQueue.cancel();
      });

      test('Should receive camera error events', () async {
        // Act
        final Stream<CameraErrorEvent> errorStream =
            plugin.onCameraError(cameraId);
        final StreamQueue<CameraErrorEvent> streamQueue =
            StreamQueue<CameraErrorEvent>(errorStream);

        // Emit test events
        final CameraErrorEvent event =
            CameraErrorEvent(cameraId, 'Error Description');
        await plugin.handleCameraMethodCall(
            MethodCall('error', event.toJson()), cameraId);
        await plugin.handleCameraMethodCall(
            MethodCall('error', event.toJson()), cameraId);
        await plugin.handleCameraMethodCall(
            MethodCall('error', event.toJson()), cameraId);

        // Assert
        expect(await streamQueue.next, event);
        expect(await streamQueue.next, event);
        expect(await streamQueue.next, event);

        // Clean up
        await streamQueue.cancel();
      });
    });

    group('Function Tests', () {
      late MockCameraApi mockApi;
      late CameraLinux plugin;
      late int cameraId;

      setUp(() async {
        mockApi = MockCameraApi();
        when(mockApi.create(any, any)).thenAnswer((_) async => 1);
        when(mockApi.initialize(any))
            .thenAnswer((_) async => PlatformSize(width: 1920, height: 1080));
        plugin = CameraLinux(api: mockApi);
        cameraId = await plugin.createCameraWithSettings(
          const CameraDescription(
            name: 'Test',
            lensDirection: CameraLensDirection.back,
            sensorOrientation: 0,
          ),
          const MediaSettings(
            resolutionPreset: ResolutionPreset.low,
            fps: 15,
            videoBitrate: 200000,
            audioBitrate: 32000,
            enableAudio: true,
          ),
        );
        await plugin.initializeCamera(cameraId);
        clearInteractions(mockApi);
      });

      test('Should fetch CameraDescription instances for available cameras',
          () async {
        // Arrange
        when(mockApi.getCameraDescriptions()).thenAnswer(
          // As the codec gives them.
          (_) async => <Object?>[
            <Object?, Object?>{
              'name': 'MX Brio (V4L2)',
              'lensDirection': 'external',
              'sensorOrientation': 0,
            },
            <Object?, Object?>{
              'name': 'Rear',
              'lensDirection': 'back',
              'sensorOrientation': 90,
            },
            <Object?, Object?>{
              'name': 'Cabin',
              'lensDirection': 'front',
              'sensorOrientation': 270,
            },
            <Object?, Object?>{
              'name': 'Unknown',
              'lensDirection': 'sideways',
            },
          ],
        );

        // Act
        final List<CameraDescription> cameras = await plugin.availableCameras();

        // Assert
        expect(cameras.map((CameraDescription c) => c.name),
            <String>['MX Brio (V4L2)', 'Rear', 'Cabin', 'Unknown']);
        expect(
            cameras.map((CameraDescription c) => c.lensDirection),
            <CameraLensDirection>[
              CameraLensDirection.external,
              CameraLensDirection.back,
              CameraLensDirection.front,
              CameraLensDirection.external,
            ]);
        expect(cameras.map((CameraDescription c) => c.sensorOrientation),
            <int>[0, 90, 270, 0]);
        verifyNever(mockApi.getAvailableCameras());
      });

      test('Should fall back to camera names from an older plugin', () async {
        // Arrange
        when(mockApi.getCameraDescriptions()).thenAnswer((_) async =>
            throw PlatformException(code: 'channel-error', message: 'none'));
        final List<String> returnData = <String>[
          'Test 1',
          'Test 2',
        ];
        when(mockApi.getAvailableCameras()).thenAnswer((_) async => returnData);

        // Act
        final List<CameraDescription> cameras = await plugin.availableCameras();

        // Assert
        expect(cameras.length, returnData.length);
        for (int i = 0; i < returnData.length; i++) {
          expect(cameras[i].name, returnData[i]);
          // That plugin does not say, so as before.
          expect(cameras[i].lensDirection, CameraLensDirection.front);
          expect(cameras[i].sensorOrientation, 0);
        }
      });

      test(
          'Should throw CameraException when availableCameras throws a PlatformException',
          () {
        // Arrange
        const String code = 'TESTING_ERROR_CODE';
        const String message = 'Mock error message used during testing.';
        when(mockApi.getCameraDescriptions()).thenAnswer(
            (_) async => throw PlatformException(code: code, message: message));

        // Act
        expect(
          plugin.availableCameras,
          throwsA(
            isA<CameraException>()
                .having(
                    (CameraException e) => e.code, 'code', 'TESTING_ERROR_CODE')
                .having((CameraException e) => e.description, 'description',
                    'Mock error message used during testing.'),
          ),
        );
      });

      test('Should take a picture and return an XFile instance', () async {
        // Arrange
        const String stubPath = '/test/path.jpg';
        when(mockApi.takePicture(any)).thenAnswer((_) async => stubPath);

        // Act
        final XFile file = await plugin.takePicture(cameraId);

        // Assert
        expect(file.path, '/test/path.jpg');
      });

      test('prepare for video recording should no-op', () async {
        // Act
        await plugin.prepareForVideoRecording();

        // Assert
        verifyNoMoreInteractions(mockApi);
      });

      test('Should start recording a video', () async {
        // Act
        await plugin.startVideoRecording(cameraId);

        // Assert
        verify(mockApi.startVideoRecording(any));
      });

      test('Should stream images while recording, until it stops', () async {
        // Arrange
        final List<String> calls = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final channel = MethodChannel('camera_linux/image_stream/$cameraId');
        messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call.method);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        when(mockApi.stopVideoRecording(any))
            .thenAnswer((_) async => '/test/path.mp4');

        // Act
        await plugin.startVideoCapturing(VideoCaptureOptions(cameraId,
            streamCallback: (CameraImageData imageData) {}));
        await pumpEventQueue();
        expect(calls, <String>['listen']);
        await plugin.stopVideoRecording(cameraId);
        await pumpEventQueue();

        // Assert
        verify(mockApi.startVideoRecording(cameraId));
        expect(calls, <String>['listen', 'cancel']);
      });

      for (final (ImageFormatGroup asked, Object? arguments, String? sent)
          in <(ImageFormatGroup, Object?, String?)>[
        (ImageFormatGroup.unknown, null, null),
        (ImageFormatGroup.yuv420, null, 'yuv420'),
        (ImageFormatGroup.jpeg, null, 'yuv420'),
        (
          ImageFormatGroup.nv21,
          <String, String>{'imageFormat': 'nv21'},
          'nv21'
        ),
        (
          ImageFormatGroup.bgra8888,
          <String, String>{'imageFormat': 'bgra8888'},
          'bgra8888'
        ),
        // From a plugin that does not know of formats.
        (
          ImageFormatGroup.nv21,
          <String, String>{'imageFormat': 'nv21'},
          'yuv420'
        ),
      ]) {
        test('Should ask for ${asked.name()} images and take $sent', () async {
          // Arrange
          when(mockApi.initialize(any))
              .thenAnswer((_) async => PlatformSize(width: 2, height: 2));
          await plugin.initializeCamera(cameraId, imageFormatGroup: asked);
          Object? listened;
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          final channel = EventChannel('camera_linux/image_stream/$cameraId');
          messenger.setMockStreamHandler(channel, MockStreamHandler.inline(
              onListen: (Object? arguments, MockStreamHandlerEventSink events) {
            listened = arguments;
            events.success(<String, Object?>{
              'width': 2,
              'height': 2,
              'formatGroup': sent,
              'raw': 'raw',
              'planes': <Object?>[
                <String, Object?>{
                  'bytes': Uint8List(8),
                  'bytesPerRow': 2,
                },
              ],
            });
          }));
          addTearDown(() => messenger.setMockStreamHandler(channel, null));

          // Act
          final CameraImageData image =
              await plugin.onStreamedFrameAvailable(cameraId).first;

          // Assert
          expect(listened, arguments);
          expect(image.format.group.name(), sent ?? 'yuv420');
          expect(image.format.raw, 'raw');
        });
      }

      test('Should stop a video recording and return the file', () async {
        // Arrange
        const String stubPath = '/test/path.mp4';
        when(mockApi.stopVideoRecording(any)).thenAnswer((_) async => stubPath);

        // Act
        final XFile file = await plugin.stopVideoRecording(cameraId);

        // Assert
        expect(file.path, '/test/path.mp4');
      });

      test('Should pause and resume a video recording', () async {
        // Act
        await plugin.pauseVideoRecording(cameraId);
        await plugin.resumeVideoRecording(cameraId);

        // Assert
        verifyInOrder(<Object?>[
          mockApi.pauseVideoRecording(cameraId),
          mockApi.resumeVideoRecording(cameraId),
        ]);
      });

      test('Should pass on that no video is being recorded', () async {
        // Arrange
        when(mockApi.pauseVideoRecording(cameraId)).thenAnswer((_) async =>
            throw PlatformException(code: 'not_recording', message: 'none'));

        // Act and Assert
        await expectLater(
          plugin.pauseVideoRecording(cameraId),
          throwsA(isA<CameraException>()
              .having((e) => e.code, 'code', 'not_recording')),
        );
      });

      test('Should throw UnimplementedError to pause with an older plugin',
          () async {
        // Arrange
        when(mockApi.pauseVideoRecording(cameraId)).thenAnswer((_) async =>
            throw PlatformException(code: 'channel-error', message: 'none'));
        when(mockApi.resumeVideoRecording(cameraId)).thenAnswer((_) async =>
            throw PlatformException(code: 'channel-error', message: 'none'));

        // Act and Assert
        await expectLater(plugin.pauseVideoRecording(cameraId),
            throwsA(isA<UnimplementedError>()));
        await expectLater(plugin.resumeVideoRecording(cameraId),
            throwsA(isA<UnimplementedError>()));
      });

      test('Should set the flash mode with the plugin', () async {
        // Act
        for (final FlashMode mode in FlashMode.values) {
          await plugin.setFlashMode(cameraId, mode);
        }

        // Assert
        expect(
          verify(mockApi.setFlashMode(cameraId, captureAny)).captured,
          <String>['off', 'auto', 'always', 'torch'],
        );
      });

      test('Should pass on that a camera has no flash', () async {
        // Arrange
        when(mockApi.setFlashMode(cameraId, 'torch')).thenAnswer((_) async =>
            throw PlatformException(code: 'FLASH_ERROR', message: 'none'));

        // Act and assert
        await expectLater(
          () => plugin.setFlashMode(cameraId, FlashMode.torch),
          throwsA(isA<CameraException>()
              .having((CameraException e) => e.code, 'code', 'FLASH_ERROR')),
        );
      });

      test('Should lock and unlock the capture orientation', () async {
        // Act
        await plugin.lockCaptureOrientation(
            cameraId, DeviceOrientation.landscapeLeft);
        await plugin.unlockCaptureOrientation(cameraId);

        // Assert
        verify(mockApi.lockCaptureOrientation(cameraId, 'landscapeLeft'));
        verify(mockApi.unlockCaptureOrientation(cameraId));
      });

      test('Should have no flash or orientation lock with an older plugin',
          () async {
        // Arrange
        final PlatformException none =
            PlatformException(code: 'channel-error', message: 'none');
        when(mockApi.setFlashMode(cameraId, 'off'))
            .thenAnswer((_) async => throw none);
        when(mockApi.lockCaptureOrientation(cameraId, 'portraitUp'))
            .thenAnswer((_) async => throw none);
        when(mockApi.unlockCaptureOrientation(cameraId))
            .thenAnswer((_) async => throw none);

        // Act and assert
        await expectLater(
          () => plugin.setFlashMode(cameraId, FlashMode.off),
          throwsA(isA<UnimplementedError>()),
        );
        await expectLater(
          () => plugin.lockCaptureOrientation(
              cameraId, DeviceOrientation.portraitUp),
          throwsA(isA<UnimplementedError>()),
        );
        await expectLater(
          () => plugin.unlockCaptureOrientation(cameraId),
          throwsA(isA<UnimplementedError>()),
        );
      });

      test('Should set the exposure mode with the plugin', () async {
        // Act
        await plugin.setExposureMode(cameraId, ExposureMode.locked);
        await plugin.setExposureMode(cameraId, ExposureMode.auto);

        // Assert
        final VerificationResult verification =
            verify(mockApi.setExposureLocked(captureAny, captureAny));
        expect(
            verification.captured, <Object>[cameraId, true, cameraId, false]);
      });

      test('Should throw UnsupportedError when exposure point is set',
          () async {
        // Act
        expect(
          () => plugin.setExposurePoint(cameraId, null),
          throwsA(isA<UnsupportedError>()),
        );
      });

      test('Should get the exposure offsets from the plugin', () async {
        // Arrange
        when(mockApi.getMinExposureOffset(cameraId))
            .thenAnswer((_) async => -2.0);
        when(mockApi.getMaxExposureOffset(cameraId))
            .thenAnswer((_) async => 2.0);
        when(mockApi.getExposureOffsetStepSize(cameraId))
            .thenAnswer((_) async => 1.0 / 3.0);

        // Act and assert
        expect(await plugin.getMinExposureOffset(cameraId), -2.0);
        expect(await plugin.getMaxExposureOffset(cameraId), 2.0);
        expect(await plugin.getExposureOffsetStepSize(cameraId), 1.0 / 3.0);
      });

      test('Should set the exposure offset with the plugin', () async {
        // Arrange
        when(mockApi.setExposureOffset(cameraId, 0.3))
            .thenAnswer((_) async => 1.0 / 3.0);

        // Act and assert
        expect(await plugin.setExposureOffset(cameraId, 0.3), 1.0 / 3.0);
      });

      test('Should throw CameraException when the exposure offset is refused',
          () async {
        // Arrange
        when(mockApi.setExposureOffset(cameraId, 1.0))
            .thenAnswer((_) async => throw PlatformException(
                code: 'EXPOSURE_OFFSET_ERROR',
                message: 'This camera takes an exposure offset only with its '
                    'exposure locked.'));

        // Act and assert
        expect(
          () => plugin.setExposureOffset(cameraId, 1.0),
          throwsA(isA<CameraException>().having(
              (CameraException e) => e.code, 'code', 'EXPOSURE_OFFSET_ERROR')),
        );
      });

      test('Should set the focus mode with the plugin', () async {
        // Act
        await plugin.setFocusMode(cameraId, FocusMode.locked);
        await plugin.setFocusMode(cameraId, FocusMode.auto);

        // Assert
        final VerificationResult verification =
            verify(mockApi.setFocusLocked(captureAny, captureAny));
        expect(
            verification.captured, <Object>[cameraId, true, cameraId, false]);
      });

      test('Should throw UnsupportedError when focus point is set', () async {
        // Act
        expect(
          () => plugin.setFocusPoint(cameraId, null),
          throwsA(isA<UnsupportedError>()),
        );
      });

      test('Should take no exposure or focus control from an older plugin',
          () async {
        // Arrange
        final PlatformException none =
            PlatformException(code: 'channel-error', message: 'none');
        when(mockApi.setExposureLocked(cameraId, true))
            .thenAnswer((_) async => throw none);
        when(mockApi.getMinExposureOffset(cameraId))
            .thenAnswer((_) async => throw none);
        when(mockApi.getMaxExposureOffset(cameraId))
            .thenAnswer((_) async => throw none);
        when(mockApi.getExposureOffsetStepSize(cameraId))
            .thenAnswer((_) async => throw none);
        when(mockApi.setExposureOffset(cameraId, 0.5))
            .thenAnswer((_) async => throw none);
        when(mockApi.setFocusLocked(cameraId, true))
            .thenAnswer((_) async => throw none);

        // Act and assert
        expect(
          () => plugin.setExposureMode(cameraId, ExposureMode.locked),
          throwsA(isA<UnimplementedError>()),
        );
        expect(await plugin.getMinExposureOffset(cameraId), 0.0);
        expect(await plugin.getMaxExposureOffset(cameraId), 0.0);
        expect(await plugin.getExposureOffsetStepSize(cameraId), 0.0);
        expect(
          () => plugin.setExposureOffset(cameraId, 0.5),
          throwsA(isA<UnimplementedError>()),
        );
        expect(
          () => plugin.setFocusMode(cameraId, FocusMode.locked),
          throwsA(isA<UnimplementedError>()),
        );
      });

      testWidgets('Should show the texture as preview widget',
          (WidgetTester tester) async {
        // Act
        await tester.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: plugin.buildPreview(cameraId),
        ));

        // Assert
        expect(
            tester.widget<Texture>(find.byType(Texture)).textureId, cameraId);
      });

      test('Should throw UnimplementedError when handling unknown method', () {
        final CameraLinux plugin = CameraLinux(api: mockApi);

        expect(
            () => plugin.handleCameraMethodCall(
                const MethodCall('unknown_method'), 1),
            throwsA(isA<UnimplementedError>()));
      });

      test('Should get the zoom levels from the plugin', () async {
        // Arrange
        when(mockApi.getMinZoomLevel(cameraId)).thenAnswer((_) async => 1.0);
        when(mockApi.getMaxZoomLevel(cameraId)).thenAnswer((_) async => 4.0);

        // Act and assert
        expect(await plugin.getMinZoomLevel(cameraId), 1.0);
        expect(await plugin.getMaxZoomLevel(cameraId), 4.0);
      });

      test('Should set the zoom level with the plugin', () async {
        // Act
        await plugin.setZoomLevel(cameraId, 2.5);

        // Assert
        final VerificationResult verification =
            verify(mockApi.setZoomLevel(captureAny, captureAny));
        expect(verification.captured, <Object>[cameraId, 2.5]);
      });

      test('Should throw CameraException when the zoom level is refused',
          () async {
        // Arrange
        when(mockApi.setZoomLevel(cameraId, 9.0)).thenAnswer((_) async =>
            throw PlatformException(
                code: 'ZOOM_ERROR',
                message: 'Zoom level 9 is not from 1 to 4.'));

        // Act and assert
        expect(
          () => plugin.setZoomLevel(cameraId, 9.0),
          throwsA(isA<CameraException>()
              .having((CameraException e) => e.code, 'code', 'ZOOM_ERROR')),
        );
      });

      test('Should take no zoom from an older plugin', () async {
        // Arrange
        final PlatformException none =
            PlatformException(code: 'channel-error', message: 'none');
        when(mockApi.getMinZoomLevel(cameraId))
            .thenAnswer((_) async => throw none);
        when(mockApi.getMaxZoomLevel(cameraId))
            .thenAnswer((_) async => throw none);
        when(mockApi.setZoomLevel(cameraId, 2.0))
            .thenAnswer((_) async => throw none);

        // Act and assert
        expect(await plugin.getMinZoomLevel(cameraId), 1.0);
        expect(await plugin.getMaxZoomLevel(cameraId), 1.0);
        expect(
          () => plugin.setZoomLevel(cameraId, 2.0),
          throwsA(isA<UnimplementedError>()),
        );
      });

      test('Should pause the camera preview', () async {
        // Act
        await plugin.pausePreview(cameraId);

        // Assert
        final VerificationResult verification =
            verify(mockApi.pausePreview(captureAny));
        expect(verification.captured[0], cameraId);
      });

      test('Should resume the camera preview', () async {
        // Act
        await plugin.resumePreview(cameraId);

        // Assert
        final VerificationResult verification =
            verify(mockApi.resumePreview(captureAny));
        expect(verification.captured[0], cameraId);
      });
    });
  });
}
