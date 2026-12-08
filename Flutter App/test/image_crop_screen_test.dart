import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:inventario/l10n/app_localizations.dart';
import 'package:inventario/services/data_service.dart';
import 'package:inventario/widgets/image_crop_screen.dart';
import 'package:inventario/widgets/image_viewer.dart';
import 'package:provider/provider.dart';

class _FakeAttachmentDataService extends DataService {
  final Map<String, String> attachmentPaths;
  final Map<String, String> syncPaths;
  final bool throwOnGetOrDownload;
  String? lastRequestedFilename;
  String? lastRequestedInventoryId;

  _FakeAttachmentDataService({
    this.attachmentPaths = const {},
    this.syncPaths = const {},
    this.throwOnGetOrDownload = false,
  });

  @override
  Future<String> getOrDownloadAttachment(
    String filename, [
    String? invId,
  ]) async {
    lastRequestedFilename = filename;
    lastRequestedInventoryId = invId;
    if (throwOnGetOrDownload) {
      throw Exception('Simulated download failure');
    }
    final key = '${invId ?? ''}|$filename';
    return attachmentPaths[key] ?? attachmentPaths[filename] ?? '';
  }

  @override
  String getLocalAttachmentPathSync(String filename, [String? invId]) {
    final key = '${invId ?? ''}|$filename';
    return syncPaths[key] ?? syncPaths[filename] ?? '';
  }
}

Widget _wrapApp(
  Widget home, {
  Locale locale = const Locale('en'),
  DataService? dataService,
}) {
  final app = MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: home,
  );
  if (dataService != null) {
    return ChangeNotifierProvider<DataService>.value(
      value: dataService,
      child: app,
    );
  }
  return app;
}

/// Creates a 400x200 image whose 4 quadrants have distinct solid colors:
/// Top-left: Red, Top-right: Green, Bottom-left: Blue, Bottom-right: Yellow.
Future<File> _createQuadrantTestImage(Directory dir, String name) async {
  final image = img.Image(width: 400, height: 200);
  for (int y = 0; y < 200; y++) {
    for (int x = 0; x < 400; x++) {
      if (x < 200 && y < 100) {
        image.setPixelRgb(x, y, 240, 20, 20); // Red
      } else if (x >= 200 && y < 100) {
        image.setPixelRgb(x, y, 20, 220, 20); // Green
      } else if (x < 200 && y >= 100) {
        image.setPixelRgb(x, y, 20, 20, 240); // Blue
      } else {
        image.setPixelRgb(x, y, 240, 230, 20); // Yellow
      }
    }
  }
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(img.encodePng(image), flush: true);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Image crop math unit tests', () {
    test('computeImageDisplayRect preserves aspect ratio and centers with padding', () {
      final rect = computeImageDisplayRect(
        const Size(400, 600),
        const Size(800, 400),
        padding: 20,
      );
      expect(rect.width, closeTo(360, 0.01));
      expect(rect.height, closeTo(180, 0.01));
      expect(rect.left, closeTo(20, 0.01));
      expect(rect.top, closeTo(210, 0.01));
    });

    test('hitTestCropHandle prioritizes corners, then edges, then move', () {
      const crop = Rect.fromLTRB(100, 100, 300, 300);

      expect(hitTestCropHandle(const Offset(102, 104), crop), CropHandle.topLeft);
      expect(hitTestCropHandle(const Offset(295, 105), crop), CropHandle.topRight);
      expect(hitTestCropHandle(const Offset(105, 295), crop), CropHandle.bottomLeft);
      expect(hitTestCropHandle(const Offset(298, 298), crop), CropHandle.bottomRight);

      expect(hitTestCropHandle(const Offset(200, 102), crop), CropHandle.topEdge);
      expect(hitTestCropHandle(const Offset(200, 298), crop), CropHandle.bottomEdge);
      expect(hitTestCropHandle(const Offset(102, 200), crop), CropHandle.leftEdge);
      expect(hitTestCropHandle(const Offset(298, 200), crop), CropHandle.rightEdge);

      expect(hitTestCropHandle(const Offset(200, 200), crop), CropHandle.move);
      expect(hitTestCropHandle(const Offset(10, 10), crop), isNull);
    });

    test('applyCropDrag drags corners inward and enforces bounds & minimum size', () {
      const displaySize = Size(400, 200);
      var rect = fullNormalizedCropRect;

      // Drag topLeft inward by (100px, 50px) -> (0.25, 0.25)
      rect = applyCropDrag(rect, CropHandle.topLeft, const Offset(100, 50), displaySize);
      expect(rect.left, closeTo(0.25, 0.001));
      expect(rect.top, closeTo(0.25, 0.001));
      expect(rect.right, equals(1.0));
      expect(rect.bottom, equals(1.0));

      // Drag bottomRight inward by (-100px, -50px) -> right=0.75, bottom=0.75
      rect = applyCropDrag(rect, CropHandle.bottomRight, const Offset(-100, -50), displaySize);
      expect(rect.right, closeTo(0.75, 0.001));
      expect(rect.bottom, closeTo(0.75, 0.001));

      // Attempt to drag topLeft past bottomRight -> clamped to min size
      rect = applyCropDrag(rect, CropHandle.topLeft, const Offset(500, 500), displaySize);
      expect(rect.left, lessThan(rect.right));
      expect(rect.top, lessThan(rect.bottom));
      expect(rect.width * displaySize.width, greaterThanOrEqualTo(47.9));
      expect(rect.height * displaySize.height, greaterThanOrEqualTo(47.9));

      // Move box keeps exact size and clamps inside [0, 1]
      const smallBox = Rect.fromLTRB(0.2, 0.2, 0.5, 0.6);
      final moved = applyCropDrag(smallBox, CropHandle.move, const Offset(1000, -1000), displaySize);
      expect(moved.right, closeTo(1.0, 0.001));
      expect(moved.left, closeTo(0.7, 0.001));
      expect(moved.top, closeTo(0.0, 0.001));
      expect(moved.bottom, closeTo(0.4, 0.001));
    });

    test('isCropRectModified and computeCropPixelRect behave accurately', () {
      expect(isCropRectModified(fullNormalizedCropRect), isFalse);
      expect(isCropRectModified(const Rect.fromLTRB(0.1, 0.0, 1.0, 1.0)), isTrue);

      final px = computeCropPixelRect(
        const Rect.fromLTRB(0.5, 0.5, 1.0, 1.0),
        400,
        200,
      );
      expect(px, equals(const Rect.fromLTRB(200, 100, 400, 200)));
    });
  });

  group('ImageCropScreen widget tests', () {
    late Directory tempDir;
    late File testImageFile;
    late File secondImageFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('crop_screen_test_');
      testImageFile = await _createQuadrantTestImage(tempDir, 'photo.png');
      secondImageFile = await _createQuadrantTestImage(tempDir, 'photo_2.png');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<void> waitForCropScreenLoaded(WidgetTester tester) async {
      await tester.pump();
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byKey(const Key('crop_gesture_area')).evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
    }

    testWidgets('Pressing OK without cropping returns original image path immediately', (tester) async {
      ImageCropResult? result;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<ImageCropResult>(
                    MaterialPageRoute(
                      builder: (_) => ImageCropScreen(imagePath: testImageFile.path),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await waitForCropScreenLoaded(tester);

      expect(find.byKey(const Key('crop_retry_button')), findsOneWidget);
      expect(find.byKey(const Key('crop_ok_button')), findsOneWidget);
      expect(find.byKey(const Key('crop_reset_button')), findsNothing);

      await tester.tap(find.byKey(const Key('crop_ok_button')));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.action, equals(ImageCropAction.confirm));
      expect(result!.imagePath, equals(testImageFile.path));
      expect(result!.wasCropped, isFalse);
    });

    testWidgets('Pressing Retry returns retry action and captureAndCropPhoto retakes photo', (tester) async {
      int captureCount = 0;
      String? finalPath;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  finalPath = await captureAndCropPhoto(
                    context,
                    capturePhoto: () async {
                      captureCount++;
                      return captureCount == 1
                          ? testImageFile.path
                          : secondImageFile.path;
                    },
                  );
                },
                child: const Text('Take'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Take'));
      await waitForCropScreenLoaded(tester);

      expect(captureCount, equals(1));
      expect(find.byKey(const Key('crop_retry_button')), findsOneWidget);

      // Press Retry -> should trigger second capture
      await tester.tap(find.byKey(const Key('crop_retry_button')));
      await waitForCropScreenLoaded(tester);

      expect(captureCount, equals(2));

      // Now confirm with OK
      await tester.tap(find.byKey(const Key('crop_ok_button')));
      await tester.pumpAndSettle();

      expect(finalPath, equals(secondImageFile.path));
    });

    testWidgets('Dragging top-left corner inward crops image and saves cropped JPEG on OK', (tester) async {
      ImageCropResult? result;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<ImageCropResult>(
                    MaterialPageRoute(
                      builder: (_) => ImageCropScreen(imagePath: testImageFile.path),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await waitForCropScreenLoaded(tester);

      final gestureFinder = find.byKey(const Key('crop_gesture_area'));
      expect(gestureFinder, findsOneWidget);

      final gestureRect = tester.getRect(gestureFinder);
      final displayRect = computeImageDisplayRect(
        gestureRect.size,
        const Size(400, 200),
      );

      // Global screen position of top-left corner of the image
      final topLeftGlobal = gestureRect.topLeft + displayRect.topLeft;

      // Drag top-left corner to the center of the image (cropping to bottom-right yellow quadrant!)
      await tester.dragFrom(
        topLeftGlobal,
        Offset(displayRect.width * 0.5, displayRect.height * 0.5),
      );
      await tester.pumpAndSettle();

      // Reset button should now be visible
      expect(find.byKey(const Key('crop_reset_button')), findsOneWidget);

      // Tap OK and allow async crop + JPEG encode to finish
      await tester.tap(find.byKey(const Key('crop_ok_button')));
      await tester.pump();
      for (int i = 0; i < 40 && result == null; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.action, equals(ImageCropAction.confirm));
      expect(result!.wasCropped, isTrue);
      expect(result!.imagePath, isNotNull);
      expect(result!.imagePath, isNot(equals(testImageFile.path)));
      expect(result!.imagePath!.endsWith('.jpg'), isTrue);

      final croppedFile = File(result!.imagePath!);
      addTearDown(() async {
        if (await croppedFile.exists()) {
          await croppedFile.delete();
        }
      });
      expect(croppedFile.existsSync(), isTrue);
      // Should write to temp dir, not pollute the source image directory
      expect(croppedFile.parent.path, isNot(equals(testImageFile.parent.path)));

      final decoded = img.decodeJpg(croppedFile.readAsBytesSync());
      expect(decoded, isNotNull);
      // Should be roughly half width (~200) and half height (~100)
      expect(decoded!.width, inInclusiveRange(170, 230));
      expect(decoded.height, inInclusiveRange(80, 120));

      // Center pixel of bottom-right quadrant should be yellow (high R, high G, low B)
      final centerPixel = decoded.getPixel(decoded.width ~/ 2, decoded.height ~/ 2);
      expect(centerPixel.r, greaterThan(180));
      expect(centerPixel.g, greaterThan(170));
      expect(centerPixel.b, lessThan(80));
    });

    testWidgets('Reset button restores full crop after dragging a corner', (tester) async {
      await tester.pumpWidget(
        _wrapApp(ImageCropScreen(imagePath: testImageFile.path)),
      );
      await waitForCropScreenLoaded(tester);

      final gestureFinder = find.byKey(const Key('crop_gesture_area'));
      final gestureRect = tester.getRect(gestureFinder);
      final displayRect = computeImageDisplayRect(
        gestureRect.size,
        const Size(400, 200),
      );

      await tester.dragFrom(
        gestureRect.topLeft + displayRect.bottomRight,
        Offset(-displayRect.width * 0.3, -displayRect.height * 0.3),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_reset_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('crop_reset_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_reset_button')), findsNothing);
    });

    testWidgets('ImageCropScreen with showRetry: false shows Cancel + OK and fits 320px screen without overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrapApp(
          ImageCropScreen(
            imagePath: testImageFile.path,
            showRetry: false,
          ),
          locale: const Locale('de'),
        ),
      );
      await waitForCropScreenLoaded(tester);

      expect(find.byKey(const Key('crop_retry_button')), findsNothing);
      expect(find.byKey(const Key('crop_bottom_cancel_button')), findsOneWidget);
      expect(find.byKey(const Key('crop_ok_button')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Drag a corner so the Reset button appears in the AppBar too
      final gestureFinder = find.byKey(const Key('crop_gesture_area'));
      final gestureRect = tester.getRect(gestureFinder);
      final displayRect = computeImageDisplayRect(
        gestureRect.size,
        const Size(400, 200),
      );
      await tester.dragFrom(
        gestureRect.topLeft + displayRect.topLeft,
        Offset(displayRect.width * 0.35, displayRect.height * 0.35),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_reset_button')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('resolveImageToLocalFile unit tests', () {
    late Directory tempDir;
    late Directory outputDir;
    late File localImg;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('resolve_img_src_');
      outputDir = await Directory.systemTemp.createTemp('resolve_img_out_');
      localImg = await _createQuadrantTestImage(tempDir, 'existing.png');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
      if (await outputDir.exists()) await outputDir.delete(recursive: true);
    });

    test('resolves existing absolute local file and returns null for missing/empty paths', () async {
      final resolved = await resolveImageToLocalFile(localImg.path);
      expect(resolved, isNotNull);
      expect(resolved!.path, equals(localImg.path));

      expect(await resolveImageToLocalFile(''), isNull);
      expect(
        await resolveImageToLocalFile('${tempDir.path}/does_not_exist.jpg'),
        isNull,
      );
    });

    test('downloads http/https URL into temp directory and handles 404 cleanly', () async {
      final imgBytes = await localImg.readAsBytes();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/ok.png')) {
          return http.Response.bytes(imgBytes, 200);
        }
        return http.Response('Not Found', 404);
      });

      final downloaded = await resolveImageToLocalFile(
        'https://example.com/photos/ok.png',
        httpClient: client,
        tempDirectory: outputDir,
      );
      expect(downloaded, isNotNull);
      expect(downloaded!.existsSync(), isTrue);
      expect(downloaded.path.endsWith('.png'), isTrue);
      expect(downloaded.parent.path, equals(outputDir.path));
      expect(downloaded.readAsBytesSync(), equals(imgBytes));

      final missing = await resolveImageToLocalFile(
        'https://example.com/photos/missing.png',
        httpClient: client,
        tempDirectory: outputDir,
      );
      expect(missing, isNull);
    });

    test('resolves relative attachment filename via DataService.getOrDownloadAttachment with inventoryId', () async {
      final ds = _FakeAttachmentDataService(
        attachmentPaths: {'inv-2|uuid_comp_1.png': localImg.path},
      );

      final resolved = await resolveImageToLocalFile(
        'uuid_comp_1.png',
        dataService: ds,
        inventoryId: 'inv-2',
      );
      expect(resolved, isNotNull);
      expect(resolved!.path, equals(localImg.path));
      expect(ds.lastRequestedFilename, equals('uuid_comp_1.png'));
      expect(ds.lastRequestedInventoryId, equals('inv-2'));
    });

    test('falls back to getLocalAttachmentPathSync when getOrDownloadAttachment throws', () async {
      final ds = _FakeAttachmentDataService(
        syncPaths: {'default|cached.png': localImg.path},
        throwOnGetOrDownload: true,
      );

      final resolved = await resolveImageToLocalFile(
        'cached.png',
        dataService: ds,
        inventoryId: 'default',
      );
      expect(resolved, isNotNull);
      expect(resolved!.path, equals(localImg.path));
    });
  });

  group('cropExistingImage helper widget tests', () {
    late Directory attachmentsDir;
    late Directory outputDir;
    late File attachmentImg;

    setUp(() async {
      attachmentsDir = await Directory.systemTemp.createTemp('crop_attach_');
      outputDir = await Directory.systemTemp.createTemp('crop_out_');
      attachmentImg = await _createQuadrantTestImage(attachmentsDir, 'saved_photo.png');
    });

    tearDown(() async {
      if (await attachmentsDir.exists()) {
        await attachmentsDir.delete(recursive: true);
      }
      if (await outputDir.exists()) {
        await outputDir.delete(recursive: true);
      }
    });

    Future<void> waitForCropLoaded(WidgetTester tester) async {
      await tester.pump();
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byKey(const Key('crop_gesture_area')).evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
    }

    testWidgets('returns null without creating files when OK is pressed without dragging corners', (tester) async {
      String? croppedPath = 'SENTINEL';
      final beforeFiles = outputDir.listSync().length;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  croppedPath = await cropExistingImage(
                    context,
                    imagePath: attachmentImg.path,
                    outputDirectory: outputDir,
                  );
                },
                child: const Text('Crop'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Crop'));
      await waitForCropLoaded(tester);

      expect(find.byKey(const Key('crop_retry_button')), findsNothing);
      expect(find.byKey(const Key('crop_bottom_cancel_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('crop_ok_button')));
      await tester.pumpAndSettle();

      expect(croppedPath, isNull);
      expect(outputDir.listSync().length, equals(beforeFiles));
      expect(attachmentsDir.listSync().length, equals(1));
    });

    testWidgets('returns null when bottom Cancel button is tapped after dragging corners', (tester) async {
      String? croppedPath = 'SENTINEL';

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  croppedPath = await cropExistingImage(
                    context,
                    imagePath: attachmentImg.path,
                    outputDirectory: outputDir,
                  );
                },
                child: const Text('Crop'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Crop'));
      await waitForCropLoaded(tester);

      final gestureFinder = find.byKey(const Key('crop_gesture_area'));
      final gestureRect = tester.getRect(gestureFinder);
      final displayRect = computeImageDisplayRect(
        gestureRect.size,
        const Size(400, 200),
      );
      await tester.dragFrom(
        gestureRect.topLeft + displayRect.topLeft,
        Offset(displayRect.width * 0.4, displayRect.height * 0.4),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('crop_bottom_cancel_button')));
      await tester.pumpAndSettle();

      expect(croppedPath, isNull);
      expect(outputDir.listSync(), isEmpty);
      expect(attachmentsDir.listSync().length, equals(1));
    });

    testWidgets('crops DataService attachment filename into temp dir without polluting attachments dir', (tester) async {
      final ds = _FakeAttachmentDataService(
        attachmentPaths: {'inv-9|saved_photo.png': attachmentImg.path},
      );
      String? croppedPath;
      bool done = false;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  croppedPath = await cropExistingImage(
                    context,
                    imagePath: 'saved_photo.png',
                    inventoryId: 'inv-9',
                    outputDirectory: outputDir,
                  );
                  done = true;
                },
                child: const Text('Crop Attachment'),
              ),
            ),
          ),
          dataService: ds,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Crop Attachment'));
      await waitForCropLoaded(tester);

      expect(ds.lastRequestedFilename, equals('saved_photo.png'));
      expect(ds.lastRequestedInventoryId, equals('inv-9'));

      final gestureFinder = find.byKey(const Key('crop_gesture_area'));
      final gestureRect = tester.getRect(gestureFinder);
      final displayRect = computeImageDisplayRect(
        gestureRect.size,
        const Size(400, 200),
      );
      await tester.dragFrom(
        gestureRect.topLeft + displayRect.topLeft,
        Offset(displayRect.width * 0.5, displayRect.height * 0.5),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('crop_ok_button')));
      await tester.pump();
      for (int i = 0; i < 40 && !done; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(done, isTrue);
      expect(croppedPath, isNotNull);
      final outFile = File(croppedPath!);
      expect(outFile.existsSync(), isTrue);
      expect(outFile.parent.path, equals(outputDir.path));
      // Original attachments dir must NOT have any new cropped file!
      expect(attachmentsDir.listSync().length, equals(1));
      expect(attachmentImg.existsSync(), isTrue);
    });

    testWidgets('crops HTTP URL image and cleans up temporary downloaded source file', (tester) async {
      final imgBytes = attachmentImg.readAsBytesSync();
      final client = MockClient(
        (_) async => http.Response.bytes(imgBytes, 200),
      );
      String? croppedPath;
      bool done = false;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  croppedPath = await cropExistingImage(
                    context,
                    imagePath: 'https://example.com/item.png',
                    httpClient: client,
                    outputDirectory: outputDir,
                  );
                  done = true;
                },
                child: const Text('Crop URL'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Crop URL'));
      await waitForCropLoaded(tester);

      final gestureFinder = find.byKey(const Key('crop_gesture_area'));
      final gestureRect = tester.getRect(gestureFinder);
      final displayRect = computeImageDisplayRect(
        gestureRect.size,
        const Size(400, 200),
      );
      await tester.dragFrom(
        gestureRect.topLeft + displayRect.topLeft,
        Offset(displayRect.width * 0.5, displayRect.height * 0.5),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('crop_ok_button')));
      await tester.pump();
      for (int i = 0; i < 40 && !done; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(done, isTrue);
      expect(croppedPath, isNotNull);
      expect(File(croppedPath!).existsSync(), isTrue);
      // Only the final cropped file should remain in outputDir (temp source cleaned up)
      final remaining = outputDir.listSync().map((e) => e.path).toList();
      expect(remaining, equals([croppedPath]));
    });

    testWidgets('shows localized SnackBar and returns null when image cannot be resolved', (tester) async {
      String? croppedPath = 'SENTINEL';

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  croppedPath = await cropExistingImage(
                    context,
                    imagePath: '${attachmentsDir.path}/nonexistent.jpg',
                    outputDirectory: outputDir,
                  );
                },
                child: const Text('Crop Missing'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Crop Missing'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      expect(croppedPath, isNull);
      expect(
        find.text(AppLocalizations.fromLocale(const Locale('en')).cropPhotoError),
        findsOneWidget,
      );
    });
  });

  group('FullscreenImageViewer crop support widget tests', () {
    late Directory tempDir;
    late File img1;
    late File img2;
    late File croppedImg;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('viewer_crop_test_');
      img1 = await _createQuadrantTestImage(tempDir, 'img1.png');
      img2 = await _createQuadrantTestImage(tempDir, 'img2.png');
      croppedImg = await _createQuadrantTestImage(tempDir, 'cropped.jpg');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('hides crop button when onCropImage is null', (tester) async {
      final ds = DataService();
      await tester.pumpWidget(
        _wrapApp(
          FullscreenImageViewer(images: [img1.path]),
          dataService: ds,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('viewer_crop_button')), findsNothing);
    });

    testWidgets('shows busy indicator while cropping and updates displayed image immediately when new path is returned', (tester) async {
      final ds = DataService();
      final completer = Completer<String?>();
      int? receivedIndex;
      String? receivedPath;

      await tester.pumpWidget(
        _wrapApp(
          FullscreenImageViewer(
            images: [img1.path, img2.path],
            initialIndex: 1,
            onCropImage: (index, imagePath) {
              receivedIndex = index;
              receivedPath = imagePath;
              return completer.future;
            },
          ),
          dataService: ds,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.byKey(const Key('viewer_crop_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('viewer_crop_button')));
      await tester.pump();

      expect(receivedIndex, equals(1));
      expect(receivedPath, equals(img2.path));
      expect(find.byKey(const Key('viewer_crop_loading')), findsOneWidget);
      expect(find.byKey(const Key('viewer_crop_button')), findsNothing);

      completer.complete(croppedImg.path);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('viewer_crop_loading')), findsNothing);
      expect(find.byKey(const Key('viewer_crop_button')), findsOneWidget);

      final imageWidget = tester.widget<Image>(find.byType(Image));
      expect(imageWidget.image, isA<FileImage>());
      expect((imageWidget.image as FileImage).file.path, equals(croppedImg.path));
    });

    testWidgets('keeps original image unchanged when onCropImage returns null', (tester) async {
      final ds = DataService();

      await tester.pumpWidget(
        _wrapApp(
          FullscreenImageViewer(
            images: [img1.path],
            onCropImage: (index, imagePath) async => null,
          ),
          dataService: ds,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('viewer_crop_button')));
      await tester.pumpAndSettle();

      final imageWidget = tester.widget<Image>(find.byType(Image));
      expect(imageWidget.image, isA<FileImage>());
      expect((imageWidget.image as FileImage).file.path, equals(img1.path));
    });

    testWidgets('renders top bar with crop button cleanly on 320px narrow mobile screen', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ds = DataService();
      await tester.pumpWidget(
        _wrapApp(
          FullscreenImageViewer(
            images: [img1.path, img2.path],
            onCropImage: (index, imagePath) async => null,
          ),
          dataService: ds,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('viewer_crop_button')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Crop localizations completeness', () {
    test('all supported locales define crop strings', () {
      for (final code in AppLocalizations.supportedLanguageCodes) {
        final l10n = AppLocalizations.fromLocale(Locale(code));
        expect(l10n.cropPhotoTitle, isNotEmpty, reason: 'cropPhotoTitle ($code)');
        expect(l10n.cropPhotoHint, isNotEmpty, reason: 'cropPhotoHint ($code)');
        expect(l10n.resetCrop, isNotEmpty, reason: 'resetCrop ($code)');
        expect(l10n.cropAction, isNotEmpty, reason: 'cropAction ($code)');
        expect(l10n.cropPhotoError, isNotEmpty, reason: 'cropPhotoError ($code)');
      }
    });
  });
}
