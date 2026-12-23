import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:inventario/l10n/app_localizations.dart';
import 'package:inventario/models/component.dart';
import 'package:inventario/models/feature_hint.dart';
import 'package:inventario/models/settings.dart';
import 'package:inventario/screens/files_screen.dart';
import 'package:inventario/screens/new_features_screen.dart';
import 'package:inventario/services/data_service.dart';
import 'package:inventario/services/feature_hints_service.dart';
import 'package:inventario/services/features_catalog.dart';
import 'package:inventario/services/new_features_service.dart';
import 'package:inventario/widgets/component_dialog.dart';
import 'package:inventario/widgets/component_tile.dart';
import 'package:inventario/widgets/component_view_dialog.dart';
import 'package:inventario/widgets/feature_hint_widgets.dart';
import 'package:inventario/widgets/image_crop_screen.dart';

class _HintTestDataService extends DataService {
  final Directory attachmentsDir;

  _HintTestDataService(this.attachmentsDir);

  @override
  Future<String> getLocalAttachmentPath(
    String filename, [
    String? invId,
  ]) async {
    return '${attachmentsDir.path}${Platform.pathSeparator}$filename';
  }

  @override
  String getLocalAttachmentPathSync(String filename, [String? invId]) {
    return '${attachmentsDir.path}${Platform.pathSeparator}$filename';
  }

  @override
  Future<String> getOrDownloadAttachment(
    String filename, [
    String? invId,
  ]) async {
    return '${attachmentsDir.path}${Platform.pathSeparator}$filename';
  }
}

File _createSamplePng(Directory dir, String filename) {
  final image = img.Image(width: 120, height: 80);
  for (int y = 0; y < 80; y++) {
    for (int x = 0; x < 120; x++) {
      image.setPixelRgb(x, y, 40, 140, 220);
    }
  }
  final file = File('${dir.path}${Platform.pathSeparator}$filename');
  file.writeAsBytesSync(img.encodePng(image), flush: true);
  return file;
}

Widget _buildTestApp({
  required DataService dataService,
  required Widget home,
  Locale locale = const Locale('en'),
  ThemeMode themeMode = ThemeMode.light,
}) {
  return ChangeNotifierProvider<DataService>.value(
    value: dataService,
    child: MaterialApp(
      locale: locale,
      theme: ThemeData.light(useMaterial3: true),
      darkTheme: ThemeData.dark(useMaterial3: true),
      themeMode: themeMode,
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

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxSteps = 60,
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

Future<void> _flushPersistence(WidgetTester tester) async {
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });
  await tester.pump();
}

Future<void> _waitForCropScreenReadyAndCancel(WidgetTester tester) async {
  await _pumpUntil(
    tester,
    () =>
        find.byKey(const Key('crop_bottom_cancel_button')).evaluate().isNotEmpty &&
        find
            .descendant(
              of: find.byType(ImageCropScreen),
              matching: find.byType(CircularProgressIndicator),
            )
            .evaluate()
            .isEmpty,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('crop_bottom_cancel_button')));
  await tester.pumpAndSettle();
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
}

AppSettings _buildRichSettings() {
  return AppSettings(
    containers: [
      ContainerConfig(id: 1, name: 'Cabinet 1', rows: 4, columns: 6),
    ],
    availableTags: const [
      'SMD',
      'Through-Hole',
      'Power',
      'Analog',
      'Digital',
      'Sensor',
    ],
    specialTags: [
      SpecialTag(name: 'Value', unit: 'Ω'),
      SpecialTag(name: 'Tolerance', unit: '%'),
      SpecialTag(name: 'Voltage', unit: 'V'),
      SpecialTag(name: 'Power', unit: 'W'),
      SpecialTag(name: 'Package', unit: ''),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _HintTestDataService ds;
  late AppSettings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'inventario',
      packageName: 'com.example.inventario',
      version: FeaturesCatalog.currentCatalogVersion,
      buildNumber: '1',
      buildSignature: '',
    );
    NewFeaturesService.isShowing = false;
    NewFeaturesService.versionOverride = null;
    NewFeaturesService.isAutoShowDisabledNotifier.value = false;
    FeatureHintsService.resetStateForTesting();

    tempDir = await Directory.systemTemp.createTemp('feature_hints_test_');
    ds = _HintTestDataService(tempDir);
    settings = _buildRichSettings();
    await ds.updateSettings(settings);
  });

  tearDown(() async {
    NewFeaturesService.isShowing = false;
    NewFeaturesService.versionOverride = null;
    NewFeaturesService.isAutoShowDisabledNotifier.value = false;
    FeatureHintsService.resetStateForTesting();

    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('FeatureHintsService persistence, lifecycle & opt-out', () {
    test(
      'is inactive by default before syncForCurrentCatalog() to preserve test isolation',
      () {
        expect(FeatureHintsService.activeHintIds, isEmpty);
        expect(
          FeatureHintsService.hasActiveHintForTarget(
            FeatureHintTargetIds.componentEditButton,
          ),
          isFalse,
        );
        expect(
          FeatureHintsService.hasActiveDestinationHintForTarget(
            FeatureHintTargetIds.componentDialogPhotoCrop,
          ),
          isFalse,
        );
        expect(
          FeatureHintsService.activeHintsForTarget(
            FeatureHintTargetIds.filesImageCrop,
          ),
          isEmpty,
        );
      },
    );

    test(
      'syncForCurrentCatalog() activates hints on a new catalog version drop and coalesces concurrent startup calls',
      () async {
        await Future.wait([
          FeatureHintsService.syncForCurrentCatalog(),
          FeatureHintsService.syncForCurrentCatalog(),
        ]);

        expect(
          FeatureHintsService.activeHintIds,
          containsAll([
            FeatureHintIds.photoCropCapture,
            FeatureHintIds.photoCropExisting,
          ]),
        );
        expect(
          FeatureHintsService.hasActiveEntryHintForTarget(
            FeatureHintTargetIds.componentEditButton,
          ),
          isTrue,
        );
        expect(
          FeatureHintsService.hasActiveDestinationHintForTarget(
            FeatureHintTargetIds.componentDialogPhotoCrop,
          ),
          isTrue,
        );
        expect(
          FeatureHintsService.hasActiveDestinationHintForTarget(
            FeatureHintTargetIds.componentViewPhotoCrop,
          ),
          isTrue,
        );
        expect(
          FeatureHintsService.hasActiveDestinationHintForTarget(
            FeatureHintTargetIds.filesImageCrop,
          ),
          isTrue,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString(FeatureHintsService.prefKeyHintsCatalogVersion),
          equals(FeaturesCatalog.currentCatalogVersion),
        );
        expect(
          prefs.getStringList(FeatureHintsService.prefKeyCompletedHints),
          isEmpty,
        );
      },
    );

    test(
      'dismissing the Welcome Screen (markCurrentVersionSeen) keeps contextual hints active on subsequent launches until completed',
      () async {
        // First launch: sync hints and dismiss Welcome Screen
        await FeatureHintsService.syncForCurrentCatalog();
        await NewFeaturesService.markCurrentVersionSeen();

        expect(await NewFeaturesService.shouldShow(), isFalse);
        expect(
          FeatureHintsService.activeHintIds,
          containsAll([
            FeatureHintIds.photoCropCapture,
            FeatureHintIds.photoCropExisting,
          ]),
        );

        // Simulate subsequent app launch (in-memory state cleared, prefs intact)
        FeatureHintsService.resetStateForTesting();
        expect(FeatureHintsService.activeHintIds, isEmpty);

        await FeatureHintsService.syncForCurrentCatalog();
        expect(
          FeatureHintsService.activeHintIds,
          containsAll([
            FeatureHintIds.photoCropCapture,
            FeatureHintIds.photoCropExisting,
          ]),
        );
      },
    );

    test(
      'completeHint and completeHintsForTarget persist across re-syncs, and bumping catalog version activates new hints again',
      () async {
        await FeatureHintsService.syncForCurrentCatalog();

        // Complete one hint explicitly
        await FeatureHintsService.completeHint(FeatureHintIds.photoCropCapture);
        expect(
          FeatureHintsService.activeHintIds,
          equals({FeatureHintIds.photoCropExisting}),
        );

        // Simulate restart -> photoCropCapture stays completed, photoCropExisting stays active
        FeatureHintsService.resetStateForTesting();
        await FeatureHintsService.syncForCurrentCatalog();
        expect(
          FeatureHintsService.activeHintIds,
          equals({FeatureHintIds.photoCropExisting}),
        );

        // Complete remaining hint via target ID
        await FeatureHintsService.completeHintsForTarget(
          FeatureHintTargetIds.filesImageCrop,
        );
        expect(FeatureHintsService.activeHintIds, isEmpty);

        // Re-sync on same catalog version -> stays empty
        FeatureHintsService.resetStateForTesting();
        await FeatureHintsService.syncForCurrentCatalog();
        expect(FeatureHintsService.activeHintIds, isEmpty);

        // Bump catalog version -> new drop clears completed hints and activates new ones
        const nextVersion = '1.22.0';
        const nextHint = FeatureHint(
          id: 'hint_v122_bulk_move',
          catalogVersion: nextVersion,
          featureId: 'bulk_move',
          icon: Icons.drive_file_move_outlined,
          entryTargetIds: [FeatureHintTargetIds.componentEditButton],
          destinationTargetIds: [FeatureHintTargetIds.componentDialogPhotoCrop],
        );
        FeatureHintsService.catalogVersionOverride = nextVersion;
        FeatureHintsService.catalogHintsOverride = const [nextHint];

        await FeatureHintsService.syncForCurrentCatalog();
        expect(
          FeatureHintsService.activeHintIds,
          equals({'hint_v122_bulk_move'}),
        );

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString(FeatureHintsService.prefKeyHintsCatalogVersion),
          equals(nextVersion),
        );
        expect(
          prefs.getStringList(FeatureHintsService.prefKeyCompletedHints),
          isEmpty,
        );

        // dismissHint persists and resetHints re-activates
        await FeatureHintsService.dismissHint('hint_v122_bulk_move');
        expect(FeatureHintsService.activeHintIds, isEmpty);

        await FeatureHintsService.resetHints();
        expect(
          FeatureHintsService.activeHintIds,
          equals({'hint_v122_bulk_move'}),
        );
      },
    );

    test(
      'NewFeaturesService.setDontShowOnUpdate(true) suppresses active hints and toggling back to false restores uncompleted hints',
      () async {
        await FeatureHintsService.syncForCurrentCatalog();
        await FeatureHintsService.completeHint(FeatureHintIds.photoCropCapture);
        expect(
          FeatureHintsService.activeHintIds,
          equals({FeatureHintIds.photoCropExisting}),
        );

        // Opting out immediately clears active hints
        await NewFeaturesService.setDontShowOnUpdate(true);
        expect(FeatureHintsService.activeHintIds, isEmpty);

        // Calling sync while opted out keeps hints suppressed
        await FeatureHintsService.syncForCurrentCatalog();
        expect(FeatureHintsService.activeHintIds, isEmpty);

        // Re-enabling restores ONLY uncompleted hints
        await NewFeaturesService.setDontShowOnUpdate(false);
        expect(
          FeatureHintsService.activeHintIds,
          equals({FeatureHintIds.photoCropExisting}),
        );
      },
    );

    test(
      'opting out before a new catalog drop does not swallow new-version hints when re-enabled later',
      () async {
        SharedPreferences.setMockInitialValues({
          NewFeaturesService.prefKeyDontShowOnUpdate: true,
          FeatureHintsService.prefKeyHintsCatalogVersion: '1.19.0',
          FeatureHintsService.prefKeyCompletedHints: ['old_hint'],
        });

        await FeatureHintsService.syncForCurrentCatalog();
        expect(FeatureHintsService.activeHintIds, isEmpty);

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString(FeatureHintsService.prefKeyHintsCatalogVersion),
          equals('1.19.0'),
        );

        // User re-enables feature hints -> new v1.21.0 hints activate cleanly
        await NewFeaturesService.setDontShowOnUpdate(false);
        expect(
          FeatureHintsService.activeHintIds,
          containsAll([
            FeatureHintIds.photoCropCapture,
            FeatureHintIds.photoCropExisting,
          ]),
        );
      },
    );

    test(
      'visual slot registry enforces single owner per target with priority and mount-order fallback',
      () {
        const target = FeatureHintTargetIds.componentEditButton;
        final lowFirst = Object();
        final highFirst = Object();
        final highSecond = Object();

        expect(
          FeatureHintsService.claimVisualSlot(target, lowFirst, priority: 0),
          isTrue,
        );
        expect(
          FeatureHintsService.claimVisualSlot(target, highFirst, priority: 1),
          isTrue,
        );
        expect(
          FeatureHintsService.ownsVisualSlot(target, lowFirst),
          isFalse,
        );
        expect(
          FeatureHintsService.claimVisualSlot(target, highSecond, priority: 1),
          isFalse,
        );
        expect(
          FeatureHintsService.currentVisualSlotOwner(target),
          same(highFirst),
        );

        // Releasing higher-priority owner promotes the second priority-1 item
        FeatureHintsService.releaseVisualSlot(target, highFirst);
        expect(
          FeatureHintsService.ownsVisualSlot(target, highSecond),
          isTrue,
        );

        // Releasing second priority-1 item falls back to priority-0 item
        FeatureHintsService.releaseVisualSlot(target, highSecond);
        expect(
          FeatureHintsService.ownsVisualSlot(target, lowFirst),
          isTrue,
        );

        FeatureHintsService.releaseVisualSlot(target, lowFirst);
        expect(FeatureHintsService.currentVisualSlotOwner(target), isNull);
      },
    );
  });

  group('Entry pointer widget tests (ComponentTile)', () {
    for (final config in [
      (
        label: 'mobile 390x844 light EN',
        size: const Size(390, 844),
        theme: ThemeMode.light,
        locale: const Locale('en'),
      ),
      (
        label: 'desktop 1280x800 dark IT',
        size: const Size(1280, 800),
        theme: ThemeMode.dark,
        locale: const Locale('it'),
      ),
    ]) {
      testWidgets(
        'ListView of multiple ComponentTiles shows ONLY ONE icon+arrow Edit pointer preferring a component with photos (${config.label})',
        (tester) async {
          _setViewport(tester, config.size);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          _createSamplePng(tempDir, 'esp32_photo.png');
          _createSamplePng(tempDir, 'cap_photo.png');

          final compNoPhoto = Component(
            id: 'c-no-photo',
            name: 'Resistor 10kΩ Very Long Name For Layout Check',
            description: 'Carbon film 1/4W',
            cabinet: 1,
            drawer: 'A1',
            quantity: 20,
          );
          final compWithPhoto1 = Component(
            id: 'c-photo-1',
            name: 'ESP32-WROOM-32 Dev Module Long Title',
            description: 'WiFi + Bluetooth MCU',
            cabinet: 1,
            drawer: 'A2',
            quantity: 3,
            images: ['esp32_photo.png'],
          );
          final compWithPhoto2 = Component(
            id: 'c-photo-2',
            name: 'Capacitor 100uF',
            cabinet: 1,
            drawer: 'B1',
            quantity: 12,
            images: ['cap_photo.png'],
          );

          await ds.addComponent(compNoPhoto);
          await ds.addComponent(compWithPhoto1);
          await ds.addComponent(compWithPhoto2);

          await FeatureHintsService.syncForCurrentCatalog();

          await tester.pumpWidget(
            _buildTestApp(
              dataService: ds,
              locale: config.locale,
              themeMode: config.theme,
              home: Scaffold(
                body: ListView(
                  children: [
                    KeyedSubtree(
                      key: const ValueKey('tile_no_photo'),
                      child: ComponentTile(
                        component: compNoPhoto,
                        settings: settings,
                        onTapTile: () {},
                        onEdit: () {},
                        onDuplicate: () {},
                        onIncrement: () {},
                        onDecrement: () {},
                      ),
                    ),
                    KeyedSubtree(
                      key: const ValueKey('tile_photo_1'),
                      child: ComponentTile(
                        component: compWithPhoto1,
                        settings: settings,
                        onTapTile: () {},
                        onEdit: () {},
                        onDuplicate: () {},
                        onIncrement: () {},
                        onDecrement: () {},
                      ),
                    ),
                    KeyedSubtree(
                      key: const ValueKey('tile_photo_2'),
                      child: ComponentTile(
                        component: compWithPhoto2,
                        settings: settings,
                        onTapTile: () {},
                        onEdit: () {},
                        onDuplicate: () {},
                        onIncrement: () {},
                        onDecrement: () {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);

          final badgeFinder = find.byKey(
            FeatureHintKeys.pointerBadgeKey(
              FeatureHintTargetIds.componentEditButton,
            ),
          );

          // Single slot: ONLY ONE tile renders the pointer
          expect(badgeFinder, findsOneWidget);

          // Must prefer the first component WITH photos (priority 1 > 0)
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('tile_photo_1')),
              matching: badgeFinder,
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('tile_no_photo')),
              matching: badgeFinder,
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('tile_photo_2')),
              matching: badgeFinder,
            ),
            findsNothing,
          );

          // Icon + arrow only (zero visible text inside the pointer badge)
          expect(
            find.descendant(
              of: badgeFinder,
              matching: find.byIcon(Icons.arrow_downward_rounded),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: badgeFinder,
              matching: find.byType(Icon),
            ),
            findsNWidgets(2),
          );
          expect(
            find.descendant(
              of: badgeFinder,
              matching: find.byType(Text),
            ),
            findsNothing,
          );
        },
      );
    }

    testWidgets(
      'ComponentTile displays zero pointers when hints are not synced/active',
      (tester) async {
        _createSamplePng(tempDir, 'inactive_photo.png');
        final comp = Component(
          id: 'c-inactive',
          name: 'LED Red',
          cabinet: 1,
          drawer: 'C1',
          images: ['inactive_photo.png'],
        );
        await ds.addComponent(comp);

        await tester.pumpWidget(
          _buildTestApp(
            dataService: ds,
            home: Scaffold(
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

        expect(
          find.byKey(
            FeatureHintKeys.pointerBadgeKey(
              FeatureHintTargetIds.componentEditButton,
            ),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'FeatureHintPointer renders all 4 arrow directions without text or overflow',
      (tester) async {
        FeatureHintsService.activateHintsForTesting(const [
          FeatureHint(
            id: 'dir_test_hint',
            catalogVersion: FeaturesCatalog.currentCatalogVersion,
            featureId: 'dir_test',
            icon: Icons.crop_rounded,
            entryTargetIds: ['t_right', 't_left', 't_down', 't_up'],
          ),
        ]);

        await tester.pumpWidget(
          _buildTestApp(
            dataService: ds,
            home: Scaffold(
              body: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: const [
                  FeatureHintPointer(
                    targetId: 't_right',
                    arrowDirection: AxisDirection.right,
                    child: Icon(Icons.edit),
                  ),
                  FeatureHintPointer(
                    targetId: 't_left',
                    arrowDirection: AxisDirection.left,
                    child: Icon(Icons.edit),
                  ),
                  FeatureHintPointer(
                    targetId: 't_down',
                    arrowDirection: AxisDirection.down,
                    child: Icon(Icons.edit),
                  ),
                  FeatureHintPointer(
                    targetId: 't_up',
                    arrowDirection: AxisDirection.up,
                    child: Icon(Icons.edit),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
        expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
        expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
        expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Multi-step Edit -> Scroll Guide -> Spotlight -> Completion flow', () {
    for (final config in [
      (
        label: 'mobile 390x844 light EN',
        size: const Size(390, 844),
        theme: ThemeMode.light,
        locale: const Locale('en'),
        expectedLabel: 'Crop',
      ),
      (
        label: 'mobile 390x844 dark IT',
        size: const Size(390, 844),
        theme: ThemeMode.dark,
        locale: const Locale('it'),
        expectedLabel: 'Ritaglia',
      ),
    ]) {
      testWidgets(
        'Edit pointer -> open ComponentDialog -> scroll-down guide pill -> spotlight -> dismiss completes & persists (${config.label})',
        (tester) async {
          _setViewport(tester, config.size);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          _createSamplePng(tempDir, 'resistor_edit.png');
          final compWithPhoto = Component(
            id: 'c-edit-flow',
            name: 'Precision Resistor 10k',
            description: 'Metal film 1% resistor for analog sensing stages',
            cabinet: 1,
            drawer: 'A1',
            quantity: 25,
            tags: const ['SMD', 'Analog'],
            specialTagValues: const {
              'Value': '10k',
              'Tolerance': '1',
              'Voltage': '50',
              'Power': '0.25',
              'Package': '0805',
            },
            attachments: [
              Attachment(name: 'datasheet.pdf', path: '/local/datasheet.pdf'),
              Attachment(
                name: 'Vendor link',
                path: 'https://example.com',
                isLink: true,
              ),
            ],
            images: ['resistor_edit.png'],
          );
          await ds.addComponent(compWithPhoto);
          await FeatureHintsService.syncForCurrentCatalog();

          await tester.pumpWidget(
            _buildTestApp(
              dataService: ds,
              locale: config.locale,
              themeMode: config.theme,
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ListView(
                    children: [
                      ComponentTile(
                        component: compWithPhoto,
                        settings: settings,
                        onTapTile: () {},
                        onEdit: () {
                          showDialog<dynamic>(
                            context: ctx,
                            builder: (_) => ComponentDialog(
                              existing: compWithPhoto,
                              settings: settings,
                            ),
                          );
                        },
                        onDuplicate: () {},
                        onIncrement: () {},
                        onDecrement: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Step 1: Entry pointer points at the Edit button
          final editPointerFinder = find.byKey(
            FeatureHintKeys.pointerBadgeKey(
              FeatureHintTargetIds.componentEditButton,
            ),
          );
          expect(editPointerFinder, findsOneWidget);

          // Step 2: Tap Edit button to open ComponentDialog
          await tester.tap(find.byIcon(Icons.edit_outlined));
          await tester.pumpAndSettle();

          expect(find.byType(ComponentDialog), findsOneWidget);

          // Step 3: Photos/Crop is below the fold -> scroll-down icon+arrow pill appears
          final scrollGuideFinder = find.byKey(
            FeatureHintKeys.scrollGuideKey(
              FeatureHintTargetIds.componentDialogPhotoCrop,
            ),
          );
          expect(scrollGuideFinder, findsOneWidget);
          expect(
            find.descendant(
              of: scrollGuideFinder,
              matching: find.byIcon(Icons.keyboard_double_arrow_down_rounded),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: scrollGuideFinder,
              matching: find.byType(Text),
            ),
            findsNothing,
          );

          // Step 4: Tap scroll guide -> smoothly scrolls to Photos/Crop and hides pill
          await tester.tap(scrollGuideFinder);
          await tester.pumpAndSettle();

          expect(scrollGuideFinder, findsNothing);

          final spotlightFinder = find.byKey(
            FeatureHintKeys.spotlightKey(
              FeatureHintTargetIds.componentDialogPhotoCrop,
            ),
          );
          expect(spotlightFinder, findsOneWidget);
          expect(
            find.descendant(
              of: spotlightFinder,
              matching: find.byIcon(Icons.arrow_downward_rounded),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: spotlightFinder,
              matching: find.text(config.expectedLabel),
            ),
            findsOneWidget,
          );

          // Step 5: Dismiss spotlight -> completes & persists hints
          final dismissFinder = find.byKey(
            FeatureHintKeys.spotlightDismissKey(
              FeatureHintTargetIds.componentDialogPhotoCrop,
            ),
          );
          expect(dismissFinder, findsOneWidget);
          await tester.tap(dismissFinder);
          await tester.pumpAndSettle();

          expect(spotlightFinder, findsNothing);
          expect(FeatureHintsService.activeHintIds, isEmpty);

          // Close ComponentDialog -> Edit button pointer is also gone
          final cancelText = config.locale.languageCode == 'it'
              ? 'Annulla'
              : 'Cancel';
          await tester.tap(find.text(cancelText));
          await tester.pumpAndSettle();

          expect(find.byType(ComponentDialog), findsNothing);
          expect(editPointerFinder, findsNothing);

          // Verify persistence in SharedPreferences across fresh re-sync
          await _flushPersistence(tester);
          final prefs = await SharedPreferences.getInstance();
          final persistedCompleted =
              prefs.getStringList(FeatureHintsService.prefKeyCompletedHints) ??
                  [];
          expect(
            persistedCompleted,
            containsAll([
              FeatureHintIds.photoCropCapture,
              FeatureHintIds.photoCropExisting,
            ]),
          );

          FeatureHintsService.resetStateForTesting();
          await FeatureHintsService.syncForCurrentCatalog();
          expect(FeatureHintsService.activeHintIds, isEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'triggering thumbnail Crop action inside ComponentDialog completes photoCropExisting hint',
      (tester) async {
        _setViewport(tester, const Size(1280, 800));
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        _createSamplePng(tempDir, 'crop_action_test.png');
        final comp = Component(
          id: 'c-crop-action',
          name: 'Inductor 47uH',
          cabinet: 1,
          drawer: 'B2',
          images: ['crop_action_test.png'],
        );
        await ds.addComponent(comp);
        await FeatureHintsService.syncForCurrentCatalog();

        await tester.pumpWidget(
          _buildTestApp(
            dataService: ds,
            home: Scaffold(
              body: ComponentDialog(
                existing: comp,
                settings: settings,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final cropBtn = find.byKey(
          const ValueKey('component_dialog_crop_image_0'),
        );
        await tester.ensureVisible(cropBtn);
        await tester.pumpAndSettle();

        expect(
          FeatureHintsService.activeHintIds,
          contains(FeatureHintIds.photoCropExisting),
        );

        await tester.tap(cropBtn);
        await _waitForCropScreenReadyAndCancel(tester);

        expect(
          FeatureHintsService.activeHintIds,
          isNot(contains(FeatureHintIds.photoCropExisting)),
        );
        expect(
          FeatureHintsService.activeHintIds,
          contains(FeatureHintIds.photoCropCapture),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FeatureHintScrollGuide shows upward double-arrow pill when target is scrolled above viewport and scrolls back up on tap',
      (tester) async {
        _setViewport(tester, const Size(390, 600));
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const targetId = 'scroll_up_target';
        final targetKey = GlobalKey();
        final scrollCtrl = ScrollController();
        addTearDown(scrollCtrl.dispose);

        FeatureHintsService.activateHintsForTesting(const [
          FeatureHint(
            id: 'scroll_up_hint',
            catalogVersion: FeaturesCatalog.currentCatalogVersion,
            featureId: 'scroll_up_feature',
            icon: Icons.crop_rounded,
            destinationTargetIds: [targetId],
          ),
        ]);

        await tester.pumpWidget(
          _buildTestApp(
            dataService: ds,
            home: Scaffold(
              body: SizedBox(
                height: 300,
                child: FeatureHintScrollGuide(
                  targetId: targetId,
                  targetKey: targetKey,
                  scrollController: scrollCtrl,
                  child: SingleChildScrollView(
                    controller: scrollCtrl,
                    child: Column(
                      children: [
                        FeatureHintSpotlight(
                          key: targetKey,
                          targetId: targetId,
                          child: const SizedBox(
                            height: 80,
                            width: double.infinity,
                            child: Text('Top Feature'),
                          ),
                        ),
                        const SizedBox(height: 900),
                        const Text('Bottom Anchor'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final pillFinder = find.byKey(FeatureHintKeys.scrollGuideKey(targetId));
        // Target starts visible at top -> no pill
        expect(pillFinder, findsNothing);

        // Scroll far down so target is above the viewport
        scrollCtrl.jumpTo(700);
        await tester.pumpAndSettle();

        expect(pillFinder, findsOneWidget);
        expect(
          find.descendant(
            of: pillFinder,
            matching: find.byIcon(Icons.keyboard_double_arrow_up_rounded),
          ),
          findsOneWidget,
        );

        // Tap upward pill -> scrolls target back into view and hides pill
        await tester.tap(pillFinder);
        await tester.pumpAndSettle();

        expect(pillFinder, findsNothing);
        expect(scrollCtrl.offset, lessThan(200));
      },
    );
  });

  group('ComponentViewDialog contextual hint tests', () {
    testWidgets(
      'shows scroll guide + spotlight on compact mobile (dark IT), scrolls to gallery, and completes on dismiss',
      (tester) async {
        _setViewport(tester, const Size(390, 844));
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        _createSamplePng(tempDir, 'view_dialog_photo.png');
        final comp = Component(
          id: 'c-view-mobile',
          name: 'MOSFET IRF540N',
          description: List.filled(
            18,
            'High-current N-channel power MOSFET for switching loads.',
          ).join(' '),
          cabinet: 1,
          drawer: 'C2',
          quantity: 10,
          tags: const ['Power', 'Through-Hole', 'Analog', 'SMD', 'Digital'],
          specialTagValues: const {
            'Value': '100',
            'Tolerance': '5',
            'Voltage': '100',
            'Power': '130',
            'Package': 'TO-220',
          },
          images: ['view_dialog_photo.png'],
        );
        await ds.addComponent(comp);
        await FeatureHintsService.syncForCurrentCatalog();

        await tester.pumpWidget(
          _buildTestApp(
            dataService: ds,
            locale: const Locale('it'),
            themeMode: ThemeMode.dark,
            home: Scaffold(
              body: ComponentViewDialog(
                component: comp,
                settings: settings,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollGuideFinder = find.byKey(
          FeatureHintKeys.scrollGuideKey(
            FeatureHintTargetIds.componentViewPhotoCrop,
          ),
        );
        expect(scrollGuideFinder, findsOneWidget);

        await tester.tap(scrollGuideFinder);
        await tester.pumpAndSettle();

        expect(scrollGuideFinder, findsNothing);

        final spotlightFinder = find.byKey(
          FeatureHintKeys.spotlightKey(
            FeatureHintTargetIds.componentViewPhotoCrop,
          ),
        );
        expect(spotlightFinder, findsOneWidget);
        expect(
          find.descendant(
            of: spotlightFinder,
            matching: find.text('Ritaglia'),
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(
            FeatureHintKeys.spotlightDismissKey(
              FeatureHintTargetIds.componentViewPhotoCrop,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(spotlightFinder, findsNothing);
        expect(
          FeatureHintsService.activeHintIds,
          isNot(contains(FeatureHintIds.photoCropExisting)),
        );
        await _flushPersistence(tester);
        FeatureHintsService.resetStateForTesting();
        await FeatureHintsService.syncForCurrentCatalog();
        expect(
          FeatureHintsService.activeHintIds,
          isNot(contains(FeatureHintIds.photoCropExisting)),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'tapping inline Crop button in ComponentViewDialog completes photoCropExisting hint on desktop (1280x800 light EN)',
      (tester) async {
        _setViewport(tester, const Size(1280, 800));
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        _createSamplePng(tempDir, 'view_desktop_crop.png');
        final comp = Component(
          id: 'c-view-desktop',
          name: 'OpAmp LM358',
          cabinet: 1,
          drawer: 'A3',
          quantity: 8,
          images: ['view_desktop_crop.png'],
        );
        await ds.addComponent(comp);
        await FeatureHintsService.syncForCurrentCatalog();

        await tester.pumpWidget(
          _buildTestApp(
            dataService: ds,
            locale: const Locale('en'),
            themeMode: ThemeMode.light,
            home: Scaffold(
              body: ComponentViewDialog(
                component: comp,
                settings: settings,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final spotlightFinder = find.byKey(
          FeatureHintKeys.spotlightKey(
            FeatureHintTargetIds.componentViewPhotoCrop,
          ),
        );
        expect(spotlightFinder, findsOneWidget);

        final inlineCropBtn = find.byKey(
          const ValueKey('component_view_crop_image_0'),
        );
        expect(inlineCropBtn, findsOneWidget);

        await tester.tap(inlineCropBtn);
        await _waitForCropScreenReadyAndCancel(tester);

        expect(spotlightFinder, findsNothing);
        expect(
          FeatureHintsService.activeHintIds,
          isNot(contains(FeatureHintIds.photoCropExisting)),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'cross-inventory ComponentViewDialog omits photo crop spotlight and inline crop button',
      (tester) async {
        _createSamplePng(tempDir, 'cross_inv_photo.png');
        final comp = Component(
          id: 'c-cross-inv',
          name: 'Remote Sensor',
          cabinet: 1,
          drawer: 'D1',
          images: ['cross_inv_photo.png'],
        );
        await FeatureHintsService.syncForCurrentCatalog();

        await tester.pumpWidget(
          _buildTestApp(
            dataService: ds,
            home: Scaffold(
              body: ComponentViewDialog(
                component: comp,
                inventoryId: 'other-inventory-id',
                settings: settings,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(
            FeatureHintKeys.spotlightKey(
              FeatureHintTargetIds.componentViewPhotoCrop,
            ),
          ),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('component_view_crop_image_0')),
          findsNothing,
        );
      },
    );
  });

  group('FilesScreen contextual hint tests', () {
    for (final config in [
      (
        label: 'mobile 390x844 light EN',
        size: const Size(390, 844),
        theme: ThemeMode.light,
        locale: const Locale('en'),
        cropLabel: 'Crop',
      ),
      (
        label: 'desktop 1280x800 dark IT',
        size: const Size(1280, 800),
        theme: ThemeMode.dark,
        locale: const Locale('it'),
        cropLabel: 'Ritaglia',
      ),
    ]) {
      testWidgets(
        'highlights ONLY the first image file menu (skipping non-images and extra images) and completes hint when Crop is triggered (${config.label})',
        (tester) async {
          _setViewport(tester, config.size);
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          _createSamplePng(tempDir, 'first_img.png');
          _createSamplePng(tempDir, 'second_img.png');

          final comp = Component(
            id: 'c-files-1',
            name: 'Arduino Nano',
            cabinet: 1,
            drawer: 'A1',
            attachments: [
              Attachment(name: 'pinout.pdf', path: '/local/pinout.pdf'),
            ],
            images: ['first_img.png', 'second_img.png'],
          );
          await ds.addComponent(comp);
          await FeatureHintsService.syncForCurrentCatalog();

          await tester.pumpWidget(
            _buildTestApp(
              dataService: ds,
              locale: config.locale,
              themeMode: config.theme,
              home: const FilesScreen(),
            ),
          );
          await tester.pumpAndSettle();

          final pointerFinder = find.byKey(
            FeatureHintKeys.pointerBadgeKey(
              FeatureHintTargetIds.filesImageCrop,
            ),
          );

          // Single slot: exactly one pointer across all rows
          expect(pointerFinder, findsOneWidget);
          expect(
            find.descendant(
              of: pointerFinder,
              matching: find.byType(Text),
            ),
            findsNothing,
          );

          // Must be attached to the first image row, NOT the PDF row and NOT the second image row
          final pdfTile = find.ancestor(
            of: find.text('pinout.pdf'),
            matching: find.byType(ListTile),
          );
          final firstImgTile = find.ancestor(
            of: find.text('first_img.png'),
            matching: find.byType(ListTile),
          );
          final secondImgTile = find.ancestor(
            of: find.text('second_img.png'),
            matching: find.byType(ListTile),
          );

          expect(
            find.descendant(of: pdfTile, matching: pointerFinder),
            findsNothing,
          );
          expect(
            find.descendant(of: firstImgTile, matching: pointerFinder),
            findsOneWidget,
          );
          expect(
            find.descendant(of: secondImgTile, matching: pointerFinder),
            findsNothing,
          );

          final expectedColors = config.theme == ThemeMode.dark
              ? FeatureHintColors.dark
              : FeatureHintColors.light;

          // Open first image's 3-dots menu -> Crop entry has warm amber/yellow highlight
          final firstMenuBtn = find.descendant(
            of: firstImgTile,
            matching: find.byIcon(Icons.more_vert),
          );
          await tester.tap(firstMenuBtn);
          await tester.pumpAndSettle();

          final cropTextFinder = find.text(config.cropLabel);
          final arrowBackFinder = find.byIcon(Icons.arrow_back_rounded);
          final cropIconFinder = find.byIcon(Icons.crop);
          expect(cropTextFinder, findsOneWidget);
          expect(arrowBackFinder, findsOneWidget);
          expect(cropIconFinder, findsOneWidget);

          final menuCtx = tester.element(cropTextFinder);
          final menuPrimary = Theme.of(menuCtx).colorScheme.primary;
          final cropTextWidget = tester.widget<Text>(cropTextFinder);
          final cropIconWidget = tester.widget<Icon>(cropIconFinder);
          final arrowBackWidget = tester.widget<Icon>(arrowBackFinder);

          expect(cropIconWidget.color, equals(expectedColors.accent));
          expect(cropIconWidget.color, isNot(equals(menuPrimary)));
          expect(arrowBackWidget.color, equals(expectedColors.accent));
          expect(
            cropTextWidget.style?.color,
            equals(expectedColors.subtleChipForeground),
          );

          final cropRowContainer = tester.widget<Container>(
            find
                .ancestor(
                  of: cropTextFinder,
                  matching: find.byType(Container),
                )
                .first,
          );
          final cropRowDecoration = cropRowContainer.decoration! as BoxDecoration;
          expect(
            cropRowDecoration.color,
            equals(expectedColors.subtleChipBackground),
          );
          expect(
            (cropRowDecoration.border! as Border).top.color,
            equals(expectedColors.accent.withValues(alpha: 0.5)),
          );

          // Trigger Crop -> completes photoCropExisting & removes pointer
          await tester.tap(cropTextFinder);
          await _waitForCropScreenReadyAndCancel(tester);

          expect(pointerFinder, findsNothing);
          expect(
            FeatureHintsService.activeHintIds,
            isNot(contains(FeatureHintIds.photoCropExisting)),
          );

          // Persisted across restart
          FeatureHintsService.resetStateForTesting();
          await FeatureHintsService.syncForCurrentCatalog();
          expect(
            FeatureHintsService.activeHintIds,
            isNot(contains(FeatureHintIds.photoCropExisting)),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('FeatureHintColors warm amber/yellow-orange locator palette', () {
    for (final config in [
      (
        label: 'light theme',
        brightness: Brightness.light,
        expectedAccent: const Color(0xFFE65100),
        expectedOnAccent: Colors.white,
        expectedSurfaceTint: const Color(0xFFFFF8E1),
        expectedSubtleBg: const Color(0xFFFFF3E0),
        expectedSubtleFg: const Color(0xFFBF360C),
      ),
      (
        label: 'dark theme',
        brightness: Brightness.dark,
        expectedAccent: const Color(0xFFFF9800),
        expectedOnAccent: const Color(0xFF231100),
        expectedSurfaceTint: const Color(0xFFFF9800).withValues(alpha: 0.16),
        expectedSubtleBg: const Color(0xFF3E2723),
        expectedSubtleFg: const Color(0xFFFFE082),
      ),
    ]) {
      testWidgets(
        'matches CabinetMapView locator colors, differs from blue colorScheme.primary, and applies to Pointer, ScrollGuide & Spotlight (${config.label})',
        (tester) async {
          _setViewport(tester, const Size(420, 720));
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          const pointerTarget = 'palette_pointer_target';
          const spotlightTarget = 'palette_spotlight_target';
          final targetKey = GlobalKey();
          final scrollCtrl = ScrollController();
          addTearDown(scrollCtrl.dispose);

          FeatureHintsService.activateHintsForTesting([
            FeatureHint(
              id: 'palette_test_hint',
              catalogVersion: FeaturesCatalog.currentCatalogVersion,
              featureId: 'palette_test',
              icon: Icons.crop_rounded,
              conciseLabel: (l10n) => l10n.cropAction,
              entryTargetIds: const [pointerTarget],
              destinationTargetIds: const [spotlightTarget],
            ),
          ]);

          late FeatureHintColors resolvedColors;
          late ColorScheme resolvedScheme;

          final seededTheme = ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.blue,
              brightness: config.brightness,
            ),
          );

          await tester.pumpWidget(
            ChangeNotifierProvider<DataService>.value(
              value: ds,
              child: MaterialApp(
                locale: const Locale('en'),
                theme: seededTheme,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                home: Builder(
                  builder: (ctx) {
                    resolvedColors = FeatureHintColors.of(ctx);
                    resolvedScheme = Theme.of(ctx).colorScheme;
                    return Scaffold(
                      body: Column(
                        children: [
                          const Padding(
                            padding: EdgeInsets.all(12),
                            child: FeatureHintPointer(
                              targetId: pointerTarget,
                              child: Icon(
                                Icons.edit_outlined,
                                key: ValueKey('palette_pointer_child'),
                              ),
                            ),
                          ),
                          Expanded(
                            child: FeatureHintScrollGuide(
                              targetId: spotlightTarget,
                              targetKey: targetKey,
                              scrollController: scrollCtrl,
                              child: SingleChildScrollView(
                                controller: scrollCtrl,
                                child: Column(
                                  children: [
                                    const SizedBox(height: 900),
                                    FeatureHintSpotlight(
                                      key: targetKey,
                                      targetId: spotlightTarget,
                                      child: const SizedBox(
                                        height: 60,
                                        width: double.infinity,
                                        child: Text('Destination'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Verify FeatureHintColors palette matches CabinetMapView & differs from blue primary
          expect(resolvedColors.accent, equals(config.expectedAccent));
          expect(resolvedColors.onAccent, equals(config.expectedOnAccent));
          expect(
            resolvedColors.surfaceTint,
            equals(config.expectedSurfaceTint),
          );
          expect(
            resolvedColors.subtleChipBackground,
            equals(config.expectedSubtleBg),
          );
          expect(
            resolvedColors.subtleChipForeground,
            equals(config.expectedSubtleFg),
          );
          expect(resolvedColors.accent, isNot(equals(resolvedScheme.primary)));
          expect(
            resolvedColors.surfaceTint,
            isNot(equals(resolvedScheme.primaryContainer)),
          );

          // 2. Verify FeatureHintPointer badge & ring colors
          final pointerBadgeFinder = find.byKey(
            FeatureHintKeys.pointerBadgeKey(pointerTarget),
          );
          expect(pointerBadgeFinder, findsOneWidget);
          final pointerBadgeContainer =
              tester.widget<Container>(pointerBadgeFinder);
          final pointerBadgeDecoration =
              pointerBadgeContainer.decoration! as BoxDecoration;
          expect(pointerBadgeDecoration.color, equals(config.expectedAccent));
          expect(
            pointerBadgeDecoration.color,
            isNot(equals(resolvedScheme.primary)),
          );
          for (final icon in tester.widgetList<Icon>(
            find.descendant(
              of: pointerBadgeFinder,
              matching: find.byType(Icon),
            ),
          )) {
            expect(icon.color, equals(config.expectedOnAccent));
          }

          final pointerRingBox = tester.widget<DecoratedBox>(
            find
                .ancestor(
                  of: find.byKey(const ValueKey('palette_pointer_child')),
                  matching: find.byType(DecoratedBox),
                )
                .first,
          );
          final pointerRingDecoration =
              pointerRingBox.decoration as BoxDecoration;
          expect(
            pointerRingDecoration.color,
            equals(config.expectedSurfaceTint),
          );
          expect(
            (pointerRingDecoration.border! as Border).top.color,
            equals(config.expectedAccent),
          );

          // 3. Verify FeatureHintScrollGuide floating pill colors
          final scrollGuideFinder = find.byKey(
            FeatureHintKeys.scrollGuideKey(spotlightTarget),
          );
          expect(scrollGuideFinder, findsOneWidget);
          final scrollGuideMaterial =
              tester.widget<Material>(scrollGuideFinder);
          expect(scrollGuideMaterial.color, equals(config.expectedAccent));
          expect(
            scrollGuideMaterial.color,
            isNot(equals(resolvedScheme.primary)),
          );
          for (final icon in tester.widgetList<Icon>(
            find.descendant(
              of: scrollGuideFinder,
              matching: find.byType(Icon),
            ),
          )) {
            expect(icon.color, equals(config.expectedOnAccent));
          }

          // 4. Tap scroll guide -> verify FeatureHintSpotlight container, badge & dismiss colors
          await tester.tap(scrollGuideFinder);
          await tester.pumpAndSettle();

          final spotlightFinder = find.byKey(
            FeatureHintKeys.spotlightKey(spotlightTarget),
          );
          expect(spotlightFinder, findsOneWidget);
          final spotlightContainer = tester.widget<Container>(spotlightFinder);
          final spotlightDecoration =
              spotlightContainer.decoration! as BoxDecoration;
          expect(
            spotlightDecoration.color,
            equals(config.expectedSurfaceTint),
          );
          expect(
            (spotlightDecoration.border! as Border).top.color,
            equals(config.expectedAccent),
          );

          final spotlightLabelFinder = find.descendant(
            of: spotlightFinder,
            matching: find.text('Crop'),
          );
          expect(spotlightLabelFinder, findsOneWidget);
          expect(
            tester.widget<Text>(spotlightLabelFinder).style?.color,
            equals(config.expectedOnAccent),
          );

          final spotlightPillContainer = tester.widget<Container>(
            find
                .ancestor(
                  of: spotlightLabelFinder,
                  matching: find.byType(Container),
                )
                .first,
          );
          expect(
            (spotlightPillContainer.decoration! as BoxDecoration).color,
            equals(config.expectedAccent),
          );

          final dismissInkWellFinder = find.byKey(
            FeatureHintKeys.spotlightDismissKey(spotlightTarget),
          );
          final dismissMaterial = tester.widget<Material>(
            find
                .ancestor(
                  of: dismissInkWellFinder,
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(dismissMaterial.color, equals(config.expectedSubtleBg));
          final dismissIcon = tester.widget<Icon>(
            find.descendant(
              of: dismissInkWellFinder,
              matching: find.byIcon(Icons.close),
            ),
          );
          expect(dismissIcon.color, equals(config.expectedSubtleFg));
        },
      );
    }
  });

  group('Welcome Screen dismissal & startup checkAndPrompt integration', () {
    testWidgets(
      'dismissing Welcome Screen via Done leaves contextual hints active and checkAndPrompt keeps them active on relaunch',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            dataService: ds,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => NewFeaturesService.checkAndPrompt(ctx),
                  child: const Text('Startup'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // First startup: syncs hints AND shows Welcome Screen
        await tester.tap(find.text('Startup'));
        await tester.pumpAndSettle();

        expect(find.byType(NewFeaturesScreen), findsOneWidget);
        expect(
          FeatureHintsService.activeHintIds,
          containsAll([
            FeatureHintIds.photoCropCapture,
            FeatureHintIds.photoCropExisting,
          ]),
        );

        // Dismiss Welcome Screen via Skip
        await tester.tap(find.byKey(const Key('new_features_skip_button')));
        await tester.pumpAndSettle();

        expect(find.byType(NewFeaturesScreen), findsNothing);
        expect(
          FeatureHintsService.activeHintIds,
          containsAll([
            FeatureHintIds.photoCropCapture,
            FeatureHintIds.photoCropExisting,
          ]),
        );

        // Simulate second launch: reset in-memory state and invoke checkAndPrompt
        FeatureHintsService.resetStateForTesting();
        expect(FeatureHintsService.activeHintIds, isEmpty);

        await tester.tap(find.text('Startup'));
        await tester.pumpAndSettle();

        // Welcome Screen does NOT reappear, yet contextual hints ARE active!
        expect(find.byType(NewFeaturesScreen), findsNothing);
        expect(
          FeatureHintsService.activeHintIds,
          containsAll([
            FeatureHintIds.photoCropCapture,
            FeatureHintIds.photoCropExisting,
          ]),
        );
      },
    );
  });
}
