import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:inventario/l10n/app_localizations.dart';
import 'package:inventario/models/component.dart';
import 'package:inventario/models/search_result.dart';
import 'package:inventario/models/settings.dart';
import 'package:inventario/screens/files_screen.dart';
import 'package:inventario/services/data_service.dart';
import 'package:inventario/widgets/component_dialog.dart';
import 'package:inventario/widgets/component_tile.dart';
import 'package:inventario/widgets/component_view_dialog.dart';
import 'package:inventario/widgets/global_search_delegate.dart';
import 'package:inventario/widgets/image_crop_screen.dart';
import 'package:inventario/widgets/image_viewer.dart';

class _TestDataService extends DataService {
  final Directory attachmentsDir;
  final List<({String sourcePath, String filename, String savedName})>
      uploadCalls = [];
  int updateComponentCalls = 0;
  int updateBufferComponentCalls = 0;

  _TestDataService(this.attachmentsDir);

  @override
  Future<String?> uploadAttachment(String filePath, String filename) async {
    final savedName = 'uploaded_${uploadCalls.length + 1}_$filename';
    final destFile = File(
      '${attachmentsDir.path}${Platform.pathSeparator}$savedName',
    );
    File(filePath).copySync(destFile.path);
    uploadCalls.add((
      sourcePath: filePath,
      filename: filename,
      savedName: savedName,
    ));
    return savedName;
  }

  @override
  Future<String> getLocalAttachmentPath(String filename,
      [String? invId]) async {
    return '${attachmentsDir.path}${Platform.pathSeparator}$filename';
  }

  @override
  String getLocalAttachmentPathSync(String filename, [String? invId]) {
    return '${attachmentsDir.path}${Platform.pathSeparator}$filename';
  }

  @override
  Future<String> getOrDownloadAttachment(String filename,
      [String? invId]) async {
    return '${attachmentsDir.path}${Platform.pathSeparator}$filename';
  }

  @override
  Future<void> updateComponent(Component c) async {
    updateComponentCalls++;
    await super.updateComponent(c);
  }

  @override
  Future<void> updateBufferComponent(Component c) async {
    updateBufferComponentCalls++;
    await super.updateBufferComponent(c);
  }
}

Widget _wrapApp(
  DataService ds,
  Widget home, {
  Locale locale = const Locale('en'),
}) {
  return ChangeNotifierProvider<DataService>.value(
    value: ds,
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    ),
  );
}

/// Creates a 400x200 image with 4 distinct solid-colored quadrants:
/// Top-left: Red, Top-right: Green, Bottom-left: Blue, Bottom-right: Yellow.
File _createQuadrantImage(Directory dir, String filename) {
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
  final file = File('${dir.path}${Platform.pathSeparator}$filename');
  file.writeAsBytesSync(img.encodePng(image), flush: true);
  return file;
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxSteps = 80,
}) async {
  await tester.pump();
  for (int i = 0; i < maxSteps; i++) {
    if (condition()) break;
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    });
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _waitForCropScreenLoaded(WidgetTester tester) async {
  await _pumpUntil(
    tester,
    () =>
        find.byKey(const Key('crop_gesture_area')).evaluate().isNotEmpty &&
        find
            .descendant(
              of: find.byType(ImageCropScreen),
              matching: find.byType(CircularProgressIndicator),
            )
            .evaluate()
            .isEmpty,
  );
  await tester.pumpAndSettle();
}

/// Drags the top-left corner of the 400x200 quadrant image to the center
/// (selecting the bottom-right yellow quadrant) and taps OK, waiting until
/// [ImageCropScreen] closes and any post-crop persistence completes.
Future<void> _dragTopLeftToCenterAndConfirm(WidgetTester tester) async {
  final gestureFinder = find.byKey(const Key('crop_gesture_area'));
  expect(gestureFinder, findsOneWidget);

  final gestureRect = tester.getRect(gestureFinder);
  final displayRect = computeImageDisplayRect(
    gestureRect.size,
    const Size(400, 200),
  );
  final topLeftGlobal = gestureRect.topLeft + displayRect.topLeft;

  await tester.dragFrom(
    topLeftGlobal,
    Offset(displayRect.width * 0.5, displayRect.height * 0.5),
  );
  await tester.pumpAndSettle();

  expect(find.byKey(const Key('crop_reset_button')), findsOneWidget);

  await tester.tap(find.byKey(const Key('crop_ok_button')));
  await _pumpUntil(
    tester,
    () =>
        find.byType(ImageCropScreen).evaluate().isEmpty &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty,
  );
  await tester.pumpAndSettle();
}

void _expectYellowHalfCroppedJpeg(File file) {
  expect(file.existsSync(), isTrue);
  final decoded = img.decodeJpg(file.readAsBytesSync());
  expect(decoded, isNotNull);
  expect(decoded!.width, inInclusiveRange(160, 240));
  expect(decoded.height, inInclusiveRange(75, 125));

  final centerPixel = decoded.getPixel(decoded.width ~/ 2, decoded.height ~/ 2);
  expect(centerPixel.r, greaterThan(180));
  expect(centerPixel.g, greaterThan(170));
  expect(centerPixel.b, lessThan(80));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _TestDataService ds;
  late AppSettings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('existing_img_crop_test_');
    ds = _TestDataService(tempDir);
    settings = AppSettings(
      containers: [
        ContainerConfig(id: 1, name: 'Cabinet 1', rows: 4, columns: 6),
      ],
    );
    await ds.updateSettings(settings);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ComponentDialog pre-existing image cropping', () {
    testWidgets(
        'Cropping pre-existing image via thumbnail crop button uploads on Save',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      _createQuadrantImage(tempDir, 'existing_resistor.png');
      final existing = Component(
        id: 'comp-1',
        name: 'Resistor 10k',
        cabinet: 1,
        drawer: 'A1',
        quantity: 5,
        images: ['existing_resistor.png'],
      );
      await ds.addComponent(existing);

      dynamic dialogResult;

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  dialogResult = await showDialog<dynamic>(
                    context: ctx,
                    builder: (_) => ComponentDialog(
                      existing: existing,
                      settings: settings,
                    ),
                  );
                },
                child: const Text('Open Edit'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Edit'));
      await tester.pumpAndSettle();

      final cropBtn = find.byKey(const ValueKey('component_dialog_crop_image_0'));
      await tester.ensureVisible(cropBtn);
      expect(cropBtn, findsOneWidget);

      await tester.tap(cropBtn);
      await _waitForCropScreenLoaded(tester);

      // Must NOT show Retry button for pre-existing images
      expect(find.byKey(const Key('crop_retry_button')), findsNothing);
      expect(find.byKey(const Key('crop_bottom_cancel_button')), findsOneWidget);

      await _dragTopLeftToCenterAndConfirm(tester);

      // Not uploaded yet before tapping Save
      expect(ds.uploadCalls, isEmpty);

      final saveBtn = find.text('Save');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await _pumpUntil(
        tester,
        () => find.byType(ComponentDialog).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();

      expect(dialogResult, isA<Component>());
      final savedComp = dialogResult as Component;
      expect(ds.uploadCalls.length, equals(1));
      expect(ds.uploadCalls.first.filename, equals('resistor_10k_1.jpg'));
      expect(savedComp.images.length, equals(1));
      expect(savedComp.images.first, equals(ds.uploadCalls.first.savedName));

      final storedFile = File(
        '${tempDir.path}${Platform.pathSeparator}${savedComp.images.first}',
      );
      _expectYellowHalfCroppedJpeg(storedFile);
    });

    testWidgets(
        'Cropping pre-existing image via FullscreenImageViewer inside ComponentDialog updates on Save',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      _createQuadrantImage(tempDir, 'viewer_source.png');
      final existing = Component(
        id: 'comp-2',
        name: 'LED Green',
        cabinet: 1,
        drawer: 'B2',
        quantity: 12,
        images: ['viewer_source.png'],
      );
      await ds.addComponent(existing);

      dynamic dialogResult;

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  dialogResult = await showDialog<dynamic>(
                    context: ctx,
                    builder: (_) => ComponentDialog(
                      existing: existing,
                      settings: settings,
                    ),
                  );
                },
                child: const Text('Open Edit'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Edit'));
      await tester.pumpAndSettle();

      // Tap the thumbnail image to open FullscreenImageViewer
      final thumb = find.byKey(const ValueKey('component_dialog_image_0'));
      await tester.ensureVisible(thumb);
      await tester.tap(thumb);
      await tester.pumpAndSettle();

      expect(find.byType(FullscreenImageViewer), findsOneWidget);
      final viewerCropBtn = find.byKey(const Key('viewer_crop_button'));
      expect(viewerCropBtn, findsOneWidget);

      await tester.tap(viewerCropBtn);
      await _waitForCropScreenLoaded(tester);

      await _dragTopLeftToCenterAndConfirm(tester);

      // Still inside FullscreenImageViewer, displaying the newly cropped file
      expect(find.byType(FullscreenImageViewer), findsOneWidget);

      // Close FullscreenImageViewer
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // Now Save in ComponentDialog
      final saveBtn = find.text('Save');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await _pumpUntil(
        tester,
        () => find.byType(ComponentDialog).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();

      expect(dialogResult, isA<Component>());
      final savedComp = dialogResult as Component;
      expect(ds.uploadCalls.length, equals(1));
      expect(ds.uploadCalls.first.filename, equals('led_green_1.jpg'));
      expect(savedComp.images.first, equals(ds.uploadCalls.first.savedName));

      final storedFile = File(
        '${tempDir.path}${Platform.pathSeparator}${savedComp.images.first}',
      );
      _expectYellowHalfCroppedJpeg(storedFile);
    });

    testWidgets(
        'Canceling ComponentDialog after cropping leaves original component untouched',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      _createQuadrantImage(tempDir, 'keep_untouched.png');
      final existing = Component(
        id: 'comp-cancel',
        name: 'Capacitor 10uF',
        cabinet: 1,
        drawer: 'C1',
        images: ['keep_untouched.png'],
      );
      await ds.addComponent(existing);

      dynamic dialogResult = 'UNSET';

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  dialogResult = await showDialog<dynamic>(
                    context: ctx,
                    builder: (_) => ComponentDialog(
                      existing: existing,
                      settings: settings,
                    ),
                  );
                },
                child: const Text('Open Edit'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Edit'));
      await tester.pumpAndSettle();

      final cropBtn = find.byKey(const ValueKey('component_dialog_crop_image_0'));
      await tester.ensureVisible(cropBtn);
      await tester.tap(cropBtn);
      await _waitForCropScreenLoaded(tester);

      await _dragTopLeftToCenterAndConfirm(tester);

      // Cancel ComponentDialog instead of Save
      final cancelBtn = find.text('Cancel');
      await tester.ensureVisible(cancelBtn);
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();

      expect(dialogResult, isNull);
      expect(ds.uploadCalls, isEmpty);
      expect(ds.components.first.images, equals(['keep_untouched.png']));
    });

    testWidgets(
        'Confirming OK without modifying crop in ComponentDialog does not re-upload',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      _createQuadrantImage(tempDir, 'unmodified_photo.png');
      final existing = Component(
        id: 'comp-unmod',
        name: 'Diode 1N4148',
        cabinet: 1,
        drawer: 'A2',
        images: ['unmodified_photo.png'],
      );
      await ds.addComponent(existing);

      dynamic dialogResult;

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  dialogResult = await showDialog<dynamic>(
                    context: ctx,
                    builder: (_) => ComponentDialog(
                      existing: existing,
                      settings: settings,
                    ),
                  );
                },
                child: const Text('Open Edit'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Edit'));
      await tester.pumpAndSettle();

      final cropBtn = find.byKey(const ValueKey('component_dialog_crop_image_0'));
      await tester.ensureVisible(cropBtn);
      await tester.tap(cropBtn);
      await _waitForCropScreenLoaded(tester);

      // Press OK directly without dragging any corners
      await tester.tap(find.byKey(const Key('crop_ok_button')));
      await _pumpUntil(
        tester,
        () =>
            find.byType(ImageCropScreen).evaluate().isEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();

      final saveBtn = find.text('Save');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await _pumpUntil(
        tester,
        () => find.byType(ComponentDialog).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();

      expect(dialogResult, isA<Component>());
      expect(ds.uploadCalls, isEmpty);
      expect((dialogResult as Component).images, equals(['unmodified_photo.png']));
    });

    for (final (label, size, locale) in [
      ('320x568 small mobile (IT)', const Size(320, 568), const Locale('it')),
      ('360x800 mobile (DE)', const Size(360, 800), const Locale('de')),
    ]) {
      testWidgets(
          'ComponentDialog thumbnails with delete + crop + icon badge have no overflow or overlap on $label',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final img1 = _createQuadrantImage(tempDir, 'mob_1.png');
        final img2 = _createQuadrantImage(tempDir, 'mob_2.png');
        final img3 = _createQuadrantImage(tempDir, 'mob_3.png');
        final img4 = _createQuadrantImage(tempDir, 'mob_4.png');

        final existing = Component(
          id: 'comp-mobile',
          name: 'Mobile Layout Component',
          cabinet: 1,
          drawer: 'A1',
          images: [img1.path, img2.path, img3.path, img4.path],
        );

        await tester.pumpWidget(
          _wrapApp(
            ds,
            Scaffold(
              body: ComponentDialog(
                existing: existing,
                settings: settings,
              ),
            ),
            locale: locale,
          ),
        );
        await tester.pumpAndSettle();

        final thumbFinder = find.byKey(const ValueKey('component_dialog_image_0'));
        await tester.ensureVisible(thumbFinder);
        await tester.pumpAndSettle();

        final cropFinder =
            find.byKey(const ValueKey('component_dialog_crop_image_0'));
        final deleteFinder =
            find.byKey(const ValueKey('component_dialog_delete_image_0'));
        final badgeFinder =
            find.byKey(const ValueKey('component_dialog_icon_badge'));

        expect(thumbFinder, findsOneWidget);
        expect(cropFinder, findsOneWidget);
        expect(deleteFinder, findsOneWidget);
        expect(badgeFinder, findsOneWidget);

        final thumbRect = tester.getRect(thumbFinder);
        final cropRect = tester.getRect(cropFinder);
        final deleteRect = tester.getRect(deleteFinder);
        final badgeRect = tester.getRect(badgeFinder);

        // No overlap between any pair of controls on the thumbnail
        expect(cropRect.overlaps(deleteRect), isFalse);
        expect(cropRect.overlaps(badgeRect), isFalse);
        expect(deleteRect.overlaps(badgeRect), isFalse);

        // All controls stay cleanly inside the thumbnail bounds
        expect(cropRect.left, greaterThanOrEqualTo(thumbRect.left));
        expect(cropRect.top, greaterThanOrEqualTo(thumbRect.top));
        expect(deleteRect.right, lessThanOrEqualTo(thumbRect.right));
        expect(deleteRect.top, greaterThanOrEqualTo(thumbRect.top));
        expect(badgeRect.bottom, lessThanOrEqualTo(thumbRect.bottom));
        expect(badgeRect.left, greaterThanOrEqualTo(thumbRect.left));

        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Persistent in-place cropping from view/tile/search/files', () {
    testWidgets(
        'ComponentViewDialog persists cropped active-inventory image via DataService',
        (tester) async {
      _createQuadrantImage(tempDir, 'view_orig.png');
      final comp = Component(
        id: 'view-comp-1',
        name: 'MOSFET IRF540',
        cabinet: 1,
        drawer: 'A1',
        quantity: 4,
        images: ['view_orig.png'],
      );
      await ds.addComponent(comp);

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: ComponentViewDialog(
              component: comp,
              settings: settings,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final thumb = find.byKey(const ValueKey('component_view_image_0'));
      expect(thumb, findsOneWidget);
      await tester.tap(thumb);
      await tester.pumpAndSettle();

      expect(find.byType(FullscreenImageViewer), findsOneWidget);
      final viewerCropBtn = find.byKey(const Key('viewer_crop_button'));
      expect(viewerCropBtn, findsOneWidget);

      await tester.tap(viewerCropBtn);
      await _waitForCropScreenLoaded(tester);

      await _dragTopLeftToCenterAndConfirm(tester);

      // Should have uploaded and persisted via updateComponent
      expect(ds.uploadCalls.length, equals(1));
      expect(ds.uploadCalls.first.filename, equals('mosfet_irf540_1.jpg'));
      expect(ds.updateComponentCalls, equals(1));
      expect(ds.updateBufferComponentCalls, equals(0));
      expect(
        ds.components.first.images,
        equals([ds.uploadCalls.first.savedName]),
      );

      final persistedFile = File(
        '${tempDir.path}${Platform.pathSeparator}${ds.components.first.images.first}',
      );
      _expectYellowHalfCroppedJpeg(persistedFile);
    });

    testWidgets(
        'ComponentViewDialog persists cropped buffer image via updateBufferComponent (even with inventoryId: null)',
        (tester) async {
      _createQuadrantImage(tempDir, 'buffer_orig.png');
      final bufferComp = Component(
        id: 'buf-comp-1',
        name: 'Relay 5V',
        drawer: '',
        quantity: 2,
        images: ['buffer_orig.png'],
      );
      await ds.addBufferComponent(bufferComp);

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: ComponentViewDialog(
              component: bufferComp,
              settings: settings,
              // Matches BufferScreen._viewComponent which omits inventoryId
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('component_view_image_0')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('viewer_crop_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('viewer_crop_button')));
      await _waitForCropScreenLoaded(tester);

      await _dragTopLeftToCenterAndConfirm(tester);

      expect(ds.uploadCalls.length, equals(1));
      expect(ds.updateBufferComponentCalls, equals(1));
      expect(ds.updateComponentCalls, equals(0));
      expect(
        ds.bufferComponents.first.images,
        equals([ds.uploadCalls.first.savedName]),
      );
    });

    testWidgets(
        'ComponentViewDialog disables in-place crop for cross-inventory components',
        (tester) async {
      _createQuadrantImage(tempDir, 'other_inv.png');
      final otherComp = Component(
        id: 'other-comp-1',
        name: 'Sensor DHT22',
        cabinet: 1,
        drawer: 'D2',
        images: ['other_inv.png'],
      );

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: ComponentViewDialog(
              component: otherComp,
              inventoryId: 'some-other-inventory',
              settings: settings,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('component_view_image_0')));
      await tester.pumpAndSettle();

      expect(find.byType(FullscreenImageViewer), findsOneWidget);
      expect(find.byKey(const Key('viewer_crop_button')), findsNothing);
    });

    testWidgets(
        'ComponentTile persists cropped image via DataService from FullscreenImageViewer',
        (tester) async {
      _createQuadrantImage(tempDir, 'tile_orig.png');
      final comp = Component(
        id: 'tile-comp-1',
        name: 'OpAmp LM358',
        cabinet: 1,
        drawer: 'B3',
        quantity: 7,
        images: ['tile_orig.png'],
      );
      await ds.addComponent(comp);

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: ComponentTile(
              component: comp,
              settings: settings,
              onTapTile: () {},
              onEdit: () {},
              onDuplicate: () {},
              onIncrement: () {},
              onDecrement: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final thumb = find.byKey(const ValueKey('component_tile_image_tile-comp-1'));
      expect(thumb, findsOneWidget);
      await tester.tap(thumb);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('viewer_crop_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('viewer_crop_button')));
      await _waitForCropScreenLoaded(tester);

      await _dragTopLeftToCenterAndConfirm(tester);

      expect(ds.uploadCalls.length, equals(1));
      expect(ds.uploadCalls.first.filename, equals('opamp_lm358_1.jpg'));
      expect(ds.updateComponentCalls, equals(1));
      expect(
        ds.components.first.images,
        equals([ds.uploadCalls.first.savedName]),
      );

      final persistedFile = File(
        '${tempDir.path}${Platform.pathSeparator}${ds.components.first.images.first}',
      );
      _expectYellowHalfCroppedJpeg(persistedFile);
    });

    testWidgets(
        'GlobalSearchResultTile enables crop for active inventory & disables crop for other inventories',
        (tester) async {
      _createQuadrantImage(tempDir, 'gs_active.png');
      _createQuadrantImage(tempDir, 'gs_other.png');

      final activeComp = Component(
        id: 'gs-active-1',
        name: 'ESP32 DevKit',
        cabinet: 1,
        drawer: 'A1',
        images: ['gs_active.png'],
      );
      await ds.addComponent(activeComp);

      final otherComp = Component(
        id: 'gs-other-1',
        name: 'STM32 BluePill',
        cabinet: 1,
        drawer: 'A2',
        images: ['gs_other.png'],
      );

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: ListView(
              children: [
                GlobalSearchResultTile(
                  res: GlobalSearchResult(
                    inventoryId: ds.currentInventoryId,
                    inventoryName: 'Local Inventory',
                    component: activeComp,
                  ),
                  query: 'ESP32',
                  ds: ds,
                ),
                GlobalSearchResultTile(
                  res: GlobalSearchResult(
                    inventoryId: 'remote-other-inv',
                    inventoryName: 'Workshop',
                    component: otherComp,
                  ),
                  query: 'STM32',
                  ds: ds,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Cross-inventory result must NOT show crop button
      await tester.tap(find.byKey(const ValueKey('global_search_image_gs-other-1')));
      await tester.pumpAndSettle();
      expect(find.byType(FullscreenImageViewer), findsOneWidget);
      expect(find.byKey(const Key('viewer_crop_button')), findsNothing);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // 2. Active-inventory result MUST show crop button and persist crop
      await tester.tap(find.byKey(const ValueKey('global_search_image_gs-active-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer_crop_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('viewer_crop_button')));
      await _waitForCropScreenLoaded(tester);
      await _dragTopLeftToCenterAndConfirm(tester);

      expect(ds.uploadCalls.length, equals(1));
      expect(ds.updateComponentCalls, equals(1));
      expect(
        ds.components.first.images,
        equals([ds.uploadCalls.first.savedName]),
      );
    });

    testWidgets(
        'FilesScreen offers Crop in context menu for images (not PDFs) and persists cropped image',
        (tester) async {
      _createQuadrantImage(tempDir, 'files_photo.png');
      final comp = Component(
        id: 'files-comp-1',
        name: 'Arduino Nano',
        cabinet: 1,
        drawer: 'C2',
        images: ['files_photo.png'],
        attachments: [
          Attachment(name: 'nano_pinout.pdf', path: 'nano_pinout.pdf'),
        ],
      );
      await ds.addComponent(comp);

      await tester.pumpWidget(
        _wrapApp(
          ds,
          const FilesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // There are 2 tiles: PDF attachment first, then image
      final moreButtons = find.byIcon(Icons.more_vert);
      expect(moreButtons, findsNWidgets(2));

      // PDF menu must NOT contain Crop
      await tester.tap(moreButtons.first);
      await tester.pumpAndSettle();
      expect(find.text('Crop'), findsNothing);
      expect(find.text('Rename'), findsOneWidget);
      // Dismiss popup menu
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Image menu MUST contain Crop (and not Rename)
      await tester.tap(moreButtons.last);
      await tester.pumpAndSettle();
      expect(find.text('Crop'), findsOneWidget);
      expect(find.text('Rename'), findsNothing);

      await tester.tap(find.text('Crop'));
      await _waitForCropScreenLoaded(tester);

      expect(find.byKey(const Key('crop_retry_button')), findsNothing);
      await _dragTopLeftToCenterAndConfirm(tester);

      expect(ds.uploadCalls.length, equals(1));
      expect(ds.uploadCalls.first.filename, equals('arduino_nano_1.jpg'));
      expect(ds.updateComponentCalls, equals(1));
      expect(
        ds.components.first.images,
        equals([ds.uploadCalls.first.savedName]),
      );

      final persistedFile = File(
        '${tempDir.path}${Platform.pathSeparator}${ds.components.first.images.first}',
      );
      _expectYellowHalfCroppedJpeg(persistedFile);
    });

    testWidgets(
        'FilesScreen persists cropped image from FullscreenImageViewer when tapping image tile',
        (tester) async {
      _createQuadrantImage(tempDir, 'files_viewer_photo.png');
      final comp = Component(
        id: 'files-comp-viewer',
        name: 'ESP8266 NodeMCU',
        cabinet: 1,
        drawer: 'B1',
        images: ['files_viewer_photo.png'],
      );
      await ds.addComponent(comp);

      await tester.pumpWidget(
        _wrapApp(
          ds,
          const FilesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('files_viewer_photo.png'));
      await tester.pumpAndSettle();

      expect(find.byType(FullscreenImageViewer), findsOneWidget);
      expect(find.byKey(const Key('viewer_crop_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('viewer_crop_button')));
      await _waitForCropScreenLoaded(tester);
      await _dragTopLeftToCenterAndConfirm(tester);

      expect(ds.uploadCalls.length, equals(1));
      expect(ds.updateComponentCalls, equals(1));
      expect(
        ds.components.first.images,
        equals([ds.uploadCalls.first.savedName]),
      );

      final persistedFile = File(
        '${tempDir.path}${Platform.pathSeparator}${ds.components.first.images.first}',
      );
      _expectYellowHalfCroppedJpeg(persistedFile);
    });

    testWidgets(
        'ComponentViewDialog preserves both crops when cropping multiple images in one viewer session',
        (tester) async {
      _createQuadrantImage(tempDir, 'multi_1.png');
      _createQuadrantImage(tempDir, 'multi_2.png');
      final comp = Component(
        id: 'view-multi-1',
        name: 'Buck Converter',
        cabinet: 1,
        drawer: 'D1',
        images: ['multi_1.png', 'multi_2.png'],
      );
      await ds.addComponent(comp);

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: ComponentViewDialog(
              component: comp,
              settings: settings,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('component_view_image_0')));
      await tester.pumpAndSettle();

      // Crop first image (index 0)
      await tester.tap(find.byKey(const Key('viewer_crop_button')));
      await _waitForCropScreenLoaded(tester);
      await _dragTopLeftToCenterAndConfirm(tester);

      expect(ds.uploadCalls.length, equals(1));
      final firstCroppedName = ds.uploadCalls[0].savedName;

      // Swipe to second image (index 1) and crop it too
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(-600, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('viewer_crop_button')));
      await _waitForCropScreenLoaded(tester);
      await _dragTopLeftToCenterAndConfirm(tester);

      expect(ds.uploadCalls.length, equals(2));
      expect(ds.uploadCalls[1].filename, equals('buck_converter_2.jpg'));
      final secondCroppedName = ds.uploadCalls[1].savedName;
      expect(ds.updateComponentCalls, equals(2));
      expect(
        ds.components.first.images,
        equals([firstCroppedName, secondCroppedName]),
      );
    });

    testWidgets(
        'GlobalSearchResultTile persists _buffer_ crop, refreshes thumbnail live, and blocks cross-inventory ID collision',
        (tester) async {
      _createQuadrantImage(tempDir, 'gs_buf.png');
      _createQuadrantImage(tempDir, 'gs_collide.png');

      final activeComp = Component(
        id: 'shared-id-1',
        name: 'Active Component',
        cabinet: 1,
        drawer: 'A1',
        images: ['gs_collide.png'],
      );
      await ds.addComponent(activeComp);

      final bufComp = Component(
        id: 'gs-buf-1',
        name: 'Buffer Triac',
        drawer: '',
        images: ['gs_buf.png'],
      );
      await ds.addBufferComponent(bufComp);

      await tester.pumpWidget(
        _wrapApp(
          ds,
          Scaffold(
            body: ListView(
              children: [
                GlobalSearchResultTile(
                  res: GlobalSearchResult(
                    inventoryId: '_buffer_',
                    inventoryName: 'Buffer',
                    component: bufComp,
                  ),
                  query: 'Triac',
                  ds: ds,
                ),
                // Cross-inventory result whose component ID collides with an active component
                GlobalSearchResultTile(
                  res: GlobalSearchResult(
                    inventoryId: 'other-inv-99',
                    inventoryName: 'Other Lab',
                    component: activeComp,
                  ),
                  query: 'Active',
                  ds: ds,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Cross-inventory result with colliding ID MUST still disable crop
      await tester
          .tap(find.byKey(const ValueKey('global_search_image_shared-id-1')));
      await tester.pumpAndSettle();
      expect(find.byType(FullscreenImageViewer), findsOneWidget);
      expect(find.byKey(const Key('viewer_crop_button')), findsNothing);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // Buffer result MUST enable crop, persist via updateBufferComponent, and update tile thumbnail immediately
      await tester
          .tap(find.byKey(const ValueKey('global_search_image_gs-buf-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer_crop_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('viewer_crop_button')));
      await _waitForCropScreenLoaded(tester);
      await _dragTopLeftToCenterAndConfirm(tester);

      expect(ds.uploadCalls.length, equals(1));
      expect(ds.updateBufferComponentCalls, equals(1));
      expect(ds.updateComponentCalls, equals(0));
      final savedName = ds.uploadCalls.first.savedName;
      expect(ds.bufferComponents.first.images, equals([savedName]));

      // Close viewer and verify the GlobalSearchResultTile thumbnail rebuilt with the new file
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      final thumbImage = tester.widget<Image>(
        find.descendant(
          of: find.byKey(const ValueKey('global_search_image_gs-buf-1')),
          matching: find.byType(Image),
        ),
      );
      expect(thumbImage.image, isA<FileImage>());
      expect(
        (thumbImage.image as FileImage).file.path,
        endsWith(savedName),
      );
    });
  });

  group('resolveCropPersistTarget safety unit tests', () {
    test('strictly isolates active inventory, buffer, and cross-inventory targets',
        () async {
      final active = Component(id: 'c-active', name: 'A', drawer: 'A1');
      final buf = Component(id: 'c-buf', name: 'B', drawer: '');
      await ds.addComponent(active);
      await ds.addBufferComponent(buf);

      expect(
        resolveCropPersistTarget(ds, 'c-active'),
        equals(CropPersistTarget.activeInventory),
      );
      expect(
        resolveCropPersistTarget(ds, 'c-active',
            inventoryId: ds.currentInventoryId),
        equals(CropPersistTarget.activeInventory),
      );
      expect(
        resolveCropPersistTarget(ds, 'c-active', inventoryId: 'other-inv'),
        equals(CropPersistTarget.none),
      );
      expect(
        resolveCropPersistTarget(ds, 'c-buf'),
        equals(CropPersistTarget.buffer),
      );
      expect(
        resolveCropPersistTarget(ds, 'c-buf', inventoryId: '_buffer_'),
        equals(CropPersistTarget.buffer),
      );
      // Buffer ID queried under explicit active inventory ID must not match active inventory
      expect(
        resolveCropPersistTarget(ds, 'c-buf',
            inventoryId: ds.currentInventoryId),
        equals(CropPersistTarget.none),
      );
      expect(
        resolveCropPersistTarget(ds, 'missing-id'),
        equals(CropPersistTarget.none),
      );
    });
  });
}
