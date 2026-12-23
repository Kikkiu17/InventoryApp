import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:inventario/l10n/app_localizations.dart';
import 'package:inventario/models/component.dart';
import 'package:inventario/models/feature_hint.dart';
import 'package:inventario/screens/new_features_screen.dart';
import 'package:inventario/screens/settings_screen.dart';
import 'package:inventario/services/data_service.dart';
import 'package:inventario/services/feature_hints_service.dart';
import 'package:inventario/services/features_catalog.dart';
import 'package:inventario/services/new_features_service.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'inventario',
      packageName: 'com.example.inventario',
      version: '1.21.0',
      buildNumber: '1',
      buildSignature: '',
    );
    NewFeaturesService.isShowing = false;
    NewFeaturesService.versionOverride = null;
    NewFeaturesService.isAutoShowDisabledNotifier.value = false;
    FeatureHintsService.resetStateForTesting();
  });

  tearDown(() {
    NewFeaturesService.isShowing = false;
    NewFeaturesService.versionOverride = null;
    NewFeaturesService.isAutoShowDisabledNotifier.value = false;
    FeatureHintsService.resetStateForTesting();
  });

  Widget buildTestableWidget(
    Widget child, {
    Locale locale = const Locale('it'),
    ThemeMode themeMode = ThemeMode.light,
  }) {
    return MaterialApp(
      locale: locale,
      theme: ThemeData.light(useMaterial3: true),
      darkTheme: ThemeData.dark(useMaterial3: true),
      themeMode: themeMode,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    );
  }

  group('NewFeaturesService Unit Tests', () {
    test('Preferences toggle for dontShowOnUpdate works correctly', () async {
      SharedPreferences.setMockInitialValues({});

      expect(await NewFeaturesService.isDontShowOnUpdateEnabled(), isFalse);
      expect(NewFeaturesService.isAutoShowDisabled, isFalse);

      await NewFeaturesService.setDontShowOnUpdate(true);
      expect(await NewFeaturesService.isDontShowOnUpdateEnabled(), isTrue);
      expect(NewFeaturesService.isAutoShowDisabled, isTrue);

      await NewFeaturesService.setDontShowOnUpdate(false);
      expect(await NewFeaturesService.isDontShowOnUpdateEnabled(), isFalse);
      expect(NewFeaturesService.isAutoShowDisabled, isFalse);
    });

    test('Version seen tracking saves and retrieves correctly', () async {
      SharedPreferences.setMockInitialValues({});

      expect(await NewFeaturesService.getLastSeenVersion(), isNull);

      await NewFeaturesService.markCurrentVersionSeen('1.20.0');
      expect(await NewFeaturesService.getLastSeenVersion(), equals('1.20.0'));

      // Default call stores at least FeaturesCatalog.currentCatalogVersion
      NewFeaturesService.versionOverride = '1.20.0';
      await NewFeaturesService.markCurrentVersionSeen();
      expect(
        await NewFeaturesService.getLastSeenVersion(),
        equals(FeaturesCatalog.currentCatalogVersion),
      );

      // Newer patch app version is preserved when marking seen
      NewFeaturesService.versionOverride = '1.21.1';
      await NewFeaturesService.markCurrentVersionSeen();
      expect(await NewFeaturesService.getLastSeenVersion(), equals('1.21.1'));
    });

    test(
      'shouldShow returns true on fresh run or upgrade from 1.20.0, false when seen, patched, or disabled',
      () async {
        SharedPreferences.setMockInitialValues({});

        // Fresh run with no seen version
        expect(await NewFeaturesService.shouldShow(), isTrue);

        // Catalog version marked seen
        await NewFeaturesService.markCurrentVersionSeen('1.21.0');
        expect(await NewFeaturesService.shouldShow(), isFalse);

        // Patch bumps (1.21.1 / 1.21.2) must NOT re-trigger 1.21.0 slides
        NewFeaturesService.versionOverride = '1.21.1';
        expect(await NewFeaturesService.shouldShow(), isFalse);

        NewFeaturesService.versionOverride = '1.21.2';
        expect(await NewFeaturesService.shouldShow(), isFalse);

        // Upgrade from 1.20.0 -> 1.21.0 catalog is newer -> should show
        NewFeaturesService.versionOverride = '1.21.0';
        await NewFeaturesService.markCurrentVersionSeen('1.20.0');
        expect(await NewFeaturesService.shouldShow(), isTrue);

        // Opted out of future auto-show -> never shows automatically
        await NewFeaturesService.setDontShowOnUpdate(true);
        expect(await NewFeaturesService.shouldShow(), isFalse);
      },
    );

    test(
      'initPreferences and setDontShowOnUpdate stay synchronized with FeatureHintsService',
      () async {
        SharedPreferences.setMockInitialValues({});

        expect(FeatureHintsService.activeHintIds, isEmpty);

        // Initializing preferences syncs contextual hints for current catalog
        await NewFeaturesService.initPreferences();
        expect(
          FeatureHintsService.activeHintIds,
          containsAll([
            FeatureHintIds.photoCropCapture,
            FeatureHintIds.photoCropExisting,
          ]),
        );

        // Opting out suppresses contextual hints immediately
        await NewFeaturesService.setDontShowOnUpdate(true);
        expect(FeatureHintsService.activeHintIds, isEmpty);

        // Re-enabling restores uncompleted hints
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
  });

  group('NewFeaturesScreen Widget & Navigation Tests', () {
    testWidgets(
      'Renders single v1.21.0 slide with Back hidden, Done shown, and amber contextual hint mockup (IT)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final itL10n = AppLocalizations.fromLocale(const Locale('it'));

        await tester.pumpWidget(buildTestableWidget(const NewFeaturesScreen()));
        await tester.pumpAndSettle();

        // Header title, synced version badge, and Skip button
        expect(find.text(itL10n.newFeaturesTitle), findsOneWidget);
        expect(find.text('v1.21.0'), findsOneWidget);
        expect(find.byKey(const Key('new_features_skip_button')), findsOneWidget);

        // Single slide (contextual_feature_hints) copy and mockup elements
        expect(find.text(itL10n.newFeatureHintsCategory), findsOneWidget);
        expect(find.text(itL10n.newFeatureHintsTitle), findsOneWidget);
        expect(find.text(itL10n.newFeatureHintsSubtitle), findsOneWidget);
        expect(find.text(itL10n.newFeatureHintsStep1), findsOneWidget);
        expect(find.text(itL10n.newFeatureHintsStep2), findsOneWidget);
        expect(find.text(itL10n.newFeatureMockComponent), findsOneWidget);
        expect(find.text(itL10n.cropAction), findsOneWidget);

        // Mockup icons representing pointer, edit target, scroll guide, and dismiss
        expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
        expect(
          find.byIcon(Icons.keyboard_double_arrow_down_rounded),
          findsNWidgets(2), // Step 1 icon + floating scroll-guide pill icon
        );

        // Single-slide layout hides Back and displays Done on page 0
        expect(find.byKey(const Key('new_features_back_button')), findsNothing);
        expect(
          find.byKey(const Key('new_features_next_done_button')),
          findsOneWidget,
        );
        expect(find.text(itL10n.newFeaturesDone), findsOneWidget);
        expect(find.text(itL10n.newFeaturesNext), findsNothing);

        // "Don't show for new versions" checkbox is present
        expect(
          find.byKey(const Key('new_features_dont_show_checkbox')),
          findsOneWidget,
        );
        expect(
          find.text(itL10n.newFeaturesDontShowForNewVersions),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Toggling "Don\'t show for new versions" checkbox updates preference',
      (tester) async {
        SharedPreferences.setMockInitialValues({});

        await tester.pumpWidget(buildTestableWidget(const NewFeaturesScreen()));
        await tester.pumpAndSettle();

        final checkboxFinder =
            find.byKey(const Key('new_features_dont_show_checkbox'));
        expect(tester.widget<Checkbox>(checkboxFinder).value, isFalse);

        // Tap checkbox tile
        await tester.tap(
          find.byKey(const Key('new_features_dont_show_checkbox_tile')),
        );
        await tester.pumpAndSettle();

        expect(tester.widget<Checkbox>(checkboxFinder).value, isTrue);
        expect(await NewFeaturesService.isDontShowOnUpdateEnabled(), isTrue);

        // Tap again to uncheck
        await tester.tap(
          find.byKey(const Key('new_features_dont_show_checkbox_tile')),
        );
        await tester.pumpAndSettle();

        expect(tester.widget<Checkbox>(checkboxFinder).value, isFalse);
        expect(await NewFeaturesService.isDontShowOnUpdateEnabled(), isFalse);
      },
    );

    testWidgets(
      'Done button on page 0 dismisses single-slide screen and marks v1.21.0 seen',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final itL10n = AppLocalizations.fromLocale(const Locale('it'));

        await tester.pumpWidget(
          buildTestableWidget(
            Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => NewFeaturesService.show(ctx),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open screen
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text(itL10n.newFeaturesTitle), findsOneWidget);
        expect(find.text(itL10n.newFeaturesDone), findsOneWidget);
        expect(find.byKey(const Key('new_features_back_button')), findsNothing);

        // Tap Done directly on page 0
        await tester.tap(find.byKey(const Key('new_features_next_done_button')));
        await tester.pumpAndSettle();

        // Screen dismissed
        expect(find.text(itL10n.newFeaturesTitle), findsNothing);
        expect(find.text('Open'), findsOneWidget);

        // Version marked seen
        expect(await NewFeaturesService.getLastSeenVersion(), equals('1.21.0'));
      },
    );

    testWidgets('Skip button dismisses screen and marks v1.21.0 seen', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final itL10n = AppLocalizations.fromLocale(const Locale('it'));

      await tester.pumpWidget(
        buildTestableWidget(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => NewFeaturesService.show(ctx),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text(itL10n.newFeaturesTitle), findsOneWidget);

      // Tap Skip
      await tester.tap(find.byKey(const Key('new_features_skip_button')));
      await tester.pumpAndSettle();

      expect(find.text(itL10n.newFeaturesTitle), findsNothing);
      expect(find.text('Open'), findsOneWidget);
      expect(await NewFeaturesService.getLastSeenVersion(), equals('1.21.0'));
    });

    testWidgets(
      'System back dismissal (PopScope) marks v1.21.0 seen and persists opt-out state',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final itL10n = AppLocalizations.fromLocale(const Locale('it'));

        await tester.pumpWidget(
          buildTestableWidget(
            Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => NewFeaturesService.show(ctx),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text(itL10n.newFeaturesTitle), findsOneWidget);

        // Toggle opt-out checkbox before dismissing via system back
        await tester.tap(
          find.byKey(const Key('new_features_dont_show_checkbox_tile')),
        );
        await tester.pumpAndSettle();

        // Trigger system back button
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text(itL10n.newFeaturesTitle), findsNothing);
        expect(find.text('Open'), findsOneWidget);
        expect(await NewFeaturesService.getLastSeenVersion(), equals('1.21.0'));
        expect(await NewFeaturesService.isDontShowOnUpdateEnabled(), isTrue);
        expect(await NewFeaturesService.shouldShow(), isFalse);
      },
    );

    testWidgets(
      'Localizations work properly for v1.21.0 slide in English locale',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final enL10n = AppLocalizations.fromLocale(const Locale('en'));

        await tester.pumpWidget(
          buildTestableWidget(
            const NewFeaturesScreen(),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(enL10n.newFeaturesTitle), findsOneWidget);
        expect(find.text('v1.21.0'), findsOneWidget);
        expect(find.text(enL10n.newFeaturesSkip), findsOneWidget);
        expect(find.text(enL10n.newFeaturesDone), findsOneWidget);
        expect(find.text(enL10n.newFeaturesNext), findsNothing);
        expect(find.byKey(const Key('new_features_back_button')), findsNothing);
        expect(
          find.text(enL10n.newFeaturesDontShowForNewVersions),
          findsOneWidget,
        );

        expect(find.text(enL10n.newFeatureHintsCategory), findsOneWidget);
        expect(find.text(enL10n.newFeatureHintsTitle), findsOneWidget);
        expect(find.text(enL10n.newFeatureHintsSubtitle), findsOneWidget);
        expect(find.text(enL10n.newFeatureHintsStep1), findsOneWidget);
        expect(find.text(enL10n.newFeatureHintsStep2), findsOneWidget);
        expect(find.text(enL10n.newFeatureMockComponent), findsOneWidget);
        expect(find.text(enL10n.cropAction), findsOneWidget);
      },
    );

    testWidgets(
      'Renders cleanly with zero overflow on narrow mobile viewports (320x568 & 360x800, light & dark)',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final ds = DataService();
        ds.components.add(
          Component(
            name: 'Super Long Component Name For Narrow Mobile Overflow Testing',
            drawer: 'A1',
            images: [
              '/storage/emulated/0/DCIM/very_long_component_photo_filename_2026.jpg',
            ],
          ),
        );

        final viewports = <Size>[
          const Size(320, 568),
          const Size(360, 800),
        ];

        for (final size in viewports) {
          for (final mode in [ThemeMode.light, ThemeMode.dark]) {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;

            await tester.pumpWidget(
              ChangeNotifierProvider<DataService>.value(
                value: ds,
                child: buildTestableWidget(
                  NewFeaturesScreen(
                    key: ValueKey('${size.width}_${size.height}_${mode.name}'),
                  ),
                  themeMode: mode,
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });

  group('Settings Integration Tests', () {
    testWidgets(
      'Info and updates menu shows New Features tile and Auto-Show switch',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final ds = DataService();

        await tester.pumpWidget(
          ChangeNotifierProvider<DataService>.value(
            value: ds,
            child: buildTestableWidget(
              const SettingsScreen(initialSubmenu: SettingsSubmenu.about),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Info and updates is open
        expect(
          find.byKey(const Key('settings_new_features_tile')),
          findsOneWidget,
        );
        expect(find.text('Guida alle funzionalità'), findsOneWidget);
        expect(
          find.byKey(const Key('settings_new_features_auto_show_switch')),
          findsOneWidget,
        );

        // Tap New Features tile -> opens NewFeaturesScreen
        await tester.tap(find.byKey(const Key('settings_new_features_tile')));
        await tester.pumpAndSettle();

        expect(find.text("Novità dell'app"), findsOneWidget);
        expect(find.text('v1.21.0'), findsOneWidget);

        // Dismiss
        await tester.tap(find.byKey(const Key('new_features_skip_button')));
        await tester.pumpAndSettle();

        // Back in settings
        expect(
          find.byKey(const Key('settings_new_features_tile')),
          findsOneWidget,
        );

        // Toggle switch in settings
        final switchFinder =
            find.byKey(const Key('settings_new_features_auto_show_switch'));
        expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);

        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);
        expect(await NewFeaturesService.isDontShowOnUpdateEnabled(), isTrue);
        expect(FeatureHintsService.activeHintIds, isEmpty);

        // Turning auto-show back on restores uncompleted contextual hints
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);
        expect(await NewFeaturesService.isDontShowOnUpdateEnabled(), isFalse);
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

  group('Dynamic Sample Data & Catalog Tests', () {
    test(
      'FeatureSampleData extracts real component name in memory preferring components with images',
      () {
        final ds = DataService();
        ds.components.addAll([
          Component(
            name: 'No Image Component',
            drawer: 'A1',
          ),
          Component(
            name: 'ESP32-WROOM-32',
            description: 'Modulo WiFi e Bluetooth',
            cabinet: 2,
            drawer: 'C10',
            drawerZone: 3,
            images: ['/storage/emulated/0/DCIM/esp32_front.jpg'],
          ),
        ]);

        final l10n = AppLocalizations.fromLocale(const Locale('it'));
        final sample = FeatureSampleData.fromDataService(ds, l10n);

        expect(sample.isRealComponent, isTrue);
        expect(sample.componentName, equals('ESP32-WROOM-32'));
      },
    );

    test(
      'FeatureSampleData uses first named component when none have images',
      () {
        final ds = DataService();
        ds.components.add(
          Component(
            name: 'Condensatore 100uF',
            drawer: 'D5',
          ),
        );

        final l10n = AppLocalizations.fromLocale(const Locale('en'));
        final sample = FeatureSampleData.fromDataService(ds, l10n);

        expect(sample.isRealComponent, isTrue);
        expect(sample.componentName, equals('Condensatore 100uF'));
      },
    );

    test(
      'FeatureSampleData cleanly falls back with localized labels when DataService is empty or null',
      () {
        final ds = DataService();
        ds.components.clear();

        final itL10n = AppLocalizations.fromLocale(const Locale('it'));
        final itSample = FeatureSampleData.fromDataService(ds, itL10n);
        expect(itSample.isRealComponent, isFalse);
        expect(itSample.componentName, equals(itL10n.newFeatureMockComponent));

        final enL10n = AppLocalizations.fromLocale(const Locale('en'));
        final nullSample = FeatureSampleData.fromDataService(null, enL10n);
        expect(nullSample.isRealComponent, isFalse);
        expect(
          nullSample.componentName,
          equals(enL10n.newFeatureMockComponent),
        );
      },
    );

    testWidgets(
      'NewFeaturesScreen displays real user component name when DataService is provided',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final ds = DataService();
        ds.components.add(
          Component(
            name: 'Condensatore 100uF',
            description: 'Elettrolitico 25V',
            cabinet: 1,
            drawer: 'D5',
            drawerZone: 1,
            images: ['cap_100uf_top.jpg'],
          ),
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<DataService>.value(
            value: ds,
            child: buildTestableWidget(const NewFeaturesScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Condensatore 100uF'), findsOneWidget);
      },
    );

    test('FeaturesCatalog contains exact v1.21.0 single slide and removes v1.20.0 slides', () {
      expect(FeaturesCatalog.currentCatalogVersion, equals('1.21.0'));
      final features = FeaturesCatalog.getFeatures();
      expect(features.length, equals(1));

      final ids = features.map((f) => f.id).toList();
      expect(ids, equals(['contextual_feature_hints']));
      expect(ids, isNot(contains('photo_crop_capture')));
      expect(ids, isNot(contains('photo_crop_existing')));
    });

    test('FeaturesCatalog.getFeatureHints() binds live contextual hints to v1.21.0 catalog and targets', () {
      final featureIds =
          FeaturesCatalog.getFeatures().map((f) => f.id).toSet();
      final hints = FeaturesCatalog.getFeatureHints();

      expect(hints.length, equals(2));
      expect(
        hints.map((h) => h.id).toList(),
        equals([
          FeatureHintIds.photoCropCapture,
          FeatureHintIds.photoCropExisting,
        ]),
      );

      final enL10n = AppLocalizations.fromLocale(const Locale('en'));
      final itL10n = AppLocalizations.fromLocale(const Locale('it'));

      for (final hint in hints) {
        expect(hint.catalogVersion, equals('1.21.0'));
        expect(hint.catalogVersion, equals(FeaturesCatalog.currentCatalogVersion));
        expect(featureIds, contains(hint.featureId));
        expect(hint.entryTargetIds, contains(FeatureHintTargetIds.componentEditButton));
        expect(hint.conciseLabel?.call(enL10n), equals('Crop'));
        expect(hint.conciseLabel?.call(itL10n), equals('Ritaglia'));
      }

      final captureHint =
          hints.firstWhere((h) => h.id == FeatureHintIds.photoCropCapture);
      expect(
        captureHint.destinationTargetIds,
        equals([FeatureHintTargetIds.componentDialogPhotoCrop]),
      );

      final existingHint =
          hints.firstWhere((h) => h.id == FeatureHintIds.photoCropExisting);
      expect(
        existingHint.destinationTargetIds,
        equals([
          FeatureHintTargetIds.componentDialogPhotoCrop,
          FeatureHintTargetIds.componentViewPhotoCrop,
          FeatureHintTargetIds.filesImageCrop,
        ]),
      );
    });
  });
}
