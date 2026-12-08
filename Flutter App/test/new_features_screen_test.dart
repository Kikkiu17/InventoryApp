import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:inventario/l10n/app_localizations.dart';
import 'package:inventario/models/component.dart';
import 'package:inventario/screens/new_features_screen.dart';
import 'package:inventario/screens/settings_screen.dart';
import 'package:inventario/services/data_service.dart';
import 'package:inventario/services/features_catalog.dart';
import 'package:inventario/services/new_features_service.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'inventario',
      packageName: 'com.example.inventario',
      version: '1.20.0',
      buildNumber: '1',
      buildSignature: '',
    );
    NewFeaturesService.isShowing = false;
    NewFeaturesService.versionOverride = null;
  });

  tearDown(() {
    NewFeaturesService.isShowing = false;
    NewFeaturesService.versionOverride = null;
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

      await NewFeaturesService.markCurrentVersionSeen('1.19.3');
      expect(await NewFeaturesService.getLastSeenVersion(), equals('1.19.3'));

      // Default call stores at least FeaturesCatalog.currentCatalogVersion
      NewFeaturesService.versionOverride = '1.19.3';
      await NewFeaturesService.markCurrentVersionSeen();
      expect(
        await NewFeaturesService.getLastSeenVersion(),
        equals(FeaturesCatalog.currentCatalogVersion),
      );

      // Newer patch app version is preserved when marking seen
      NewFeaturesService.versionOverride = '1.20.1';
      await NewFeaturesService.markCurrentVersionSeen();
      expect(await NewFeaturesService.getLastSeenVersion(), equals('1.20.1'));
    });

    test(
      'shouldShow returns true on fresh run or newer catalog version, false when seen, patched, or disabled',
      () async {
        SharedPreferences.setMockInitialValues({});

        // Fresh run with no seen version
        expect(await NewFeaturesService.shouldShow(), isTrue);

        // Catalog version marked seen
        await NewFeaturesService.markCurrentVersionSeen('1.20.0');
        expect(await NewFeaturesService.shouldShow(), isFalse);

        // Patch bumps (1.20.1 / 1.20.2) must NOT re-trigger 1.20.0 slides
        NewFeaturesService.versionOverride = '1.20.1';
        expect(await NewFeaturesService.shouldShow(), isFalse);

        NewFeaturesService.versionOverride = '1.20.2';
        expect(await NewFeaturesService.shouldShow(), isFalse);

        // Previous release was seen -> 1.20.0 catalog is newer -> should show
        NewFeaturesService.versionOverride = '1.20.0';
        await NewFeaturesService.markCurrentVersionSeen('1.19.3');
        expect(await NewFeaturesService.shouldShow(), isTrue);

        // Opted out of future auto-show -> never shows automatically
        await NewFeaturesService.setDontShowOnUpdate(true);
        expect(await NewFeaturesService.shouldShow(), isFalse);
      },
    );
  });

  group('NewFeaturesScreen Widget & Navigation Tests', () {
    testWidgets(
      'Renders Page 1 with structure, category, title, visual mockup, and controls (IT)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});

        await tester.pumpWidget(buildTestableWidget(const NewFeaturesScreen()));
        await tester.pumpAndSettle();

        // Header title, synced version badge, and Skip button
        expect(find.text("Novità dell'app"), findsOneWidget);
        expect(find.text('v1.20.0'), findsOneWidget);
        expect(find.byKey(const Key('new_features_skip_button')), findsOneWidget);

        // Page 1 (photo_crop_capture) category, title, and mockup elements
        expect(find.text('Fotocamera & Ritaglio'), findsOneWidget);
        expect(find.text('Ritaglia subito dopo lo scatto'), findsOneWidget);
        expect(find.text('Riprova'), findsOneWidget);
        expect(find.text('OK'), findsOneWidget);
        expect(find.text('Resistore 10kΩ'), findsOneWidget);

        // Back button not visible on page 0
        expect(find.byKey(const Key('new_features_back_button')), findsNothing);

        // Next button visible
        expect(
          find.byKey(const Key('new_features_next_done_button')),
          findsOneWidget,
        );
        expect(find.text('Avanti'), findsOneWidget);

        // "Don't show for new versions" checkbox is present
        expect(
          find.byKey(const Key('new_features_dont_show_checkbox')),
          findsOneWidget,
        );
        expect(
          find.text('Non mostrare per le nuove versioni'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Forward and Back navigation works smoothly through both v1.20.0 pages',
      (tester) async {
        SharedPreferences.setMockInitialValues({});

        await tester.pumpWidget(buildTestableWidget(const NewFeaturesScreen()));
        await tester.pumpAndSettle();

        // Page 1
        expect(find.text('Fotocamera & Ritaglio'), findsOneWidget);
        expect(find.byKey(const Key('new_features_back_button')), findsNothing);
        expect(find.text('Avanti'), findsOneWidget);

        // Tap Next to go to Page 2 (final page)
        await tester.tap(find.byKey(const Key('new_features_next_done_button')));
        await tester.pumpAndSettle();

        // Page 2 (photo_crop_existing)
        expect(find.text('Immagini Esistenti'), findsOneWidget);
        expect(
          find.text('Ritaglia anche le immagini già salvate'),
          findsOneWidget,
        );
        expect(find.text('Resistore 10kΩ'), findsOneWidget);
        expect(find.text('Foto componente'), findsOneWidget);
        expect(find.text('Ritaglia'), findsOneWidget);
        expect(find.text('Vedi elemento'), findsOneWidget);
        expect(find.text('OK'), findsOneWidget);

        // Back button is available and primary CTA is now Done ("Ho capito")
        expect(
          find.byKey(const Key('new_features_back_button')),
          findsOneWidget,
        );
        expect(find.text('Ho capito'), findsOneWidget);
        expect(find.text('Avanti'), findsNothing);

        // Tap Back to return to Page 1
        await tester.tap(find.byKey(const Key('new_features_back_button')));
        await tester.pumpAndSettle();

        expect(find.text('Fotocamera & Ritaglio'), findsOneWidget);
        expect(find.byKey(const Key('new_features_back_button')), findsNothing);
        expect(find.text('Avanti'), findsOneWidget);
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
      'Done button on final page dismisses screen and marks version seen',
      (tester) async {
        SharedPreferences.setMockInitialValues({});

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

        expect(find.text("Novità dell'app"), findsOneWidget);

        // Navigate to Page 2 (last page)
        await tester.tap(find.byKey(const Key('new_features_next_done_button')));
        await tester.pumpAndSettle();

        expect(find.text('Ho capito'), findsOneWidget);

        // Tap Done
        await tester.tap(find.byKey(const Key('new_features_next_done_button')));
        await tester.pumpAndSettle();

        // Screen dismissed
        expect(find.text("Novità dell'app"), findsNothing);
        expect(find.text('Open'), findsOneWidget);

        // Version marked seen
        expect(await NewFeaturesService.getLastSeenVersion(), equals('1.20.0'));
      },
    );

    testWidgets('Skip button dismisses screen and marks version seen', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});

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

      expect(find.text("Novità dell'app"), findsOneWidget);

      // Tap Skip
      await tester.tap(find.byKey(const Key('new_features_skip_button')));
      await tester.pumpAndSettle();

      expect(find.text("Novità dell'app"), findsNothing);
      expect(find.text('Open'), findsOneWidget);
      expect(await NewFeaturesService.getLastSeenVersion(), equals('1.20.0'));
    });

    testWidgets(
      'System back dismissal (PopScope) marks version seen and persists opt-out state',
      (tester) async {
        SharedPreferences.setMockInitialValues({});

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

        expect(find.text("Novità dell'app"), findsOneWidget);

        // Toggle opt-out checkbox before dismissing via system back
        await tester.tap(
          find.byKey(const Key('new_features_dont_show_checkbox_tile')),
        );
        await tester.pumpAndSettle();

        // Trigger system back button
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text("Novità dell'app"), findsNothing);
        expect(find.text('Open'), findsOneWidget);
        expect(await NewFeaturesService.getLastSeenVersion(), equals('1.20.0'));
        expect(await NewFeaturesService.isDontShowOnUpdateEnabled(), isTrue);
        expect(await NewFeaturesService.shouldShow(), isFalse);
      },
    );

    testWidgets(
      'Localizations work properly across both slides in English locale',
      (tester) async {
        SharedPreferences.setMockInitialValues({});

        await tester.pumpWidget(
          buildTestableWidget(
            const NewFeaturesScreen(),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text("What's New"), findsOneWidget);
        expect(find.text('v1.20.0'), findsOneWidget);
        expect(find.text('Skip'), findsOneWidget);
        expect(find.text('Next'), findsOneWidget);
        expect(find.text("Don't show for new versions"), findsOneWidget);

        // Slide 1 (EN)
        expect(find.text('Camera & Crop'), findsOneWidget);
        expect(find.text('Crop Photos Right After Capture'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('OK'), findsOneWidget);
        expect(find.text('10kΩ Resistor'), findsOneWidget);

        // Navigate to Slide 2 (EN)
        await tester.tap(find.byKey(const Key('new_features_next_done_button')));
        await tester.pumpAndSettle();

        expect(find.text('Existing Images'), findsOneWidget);
        expect(find.text('Crop Saved Images Anytime'), findsOneWidget);
        expect(find.text('10kΩ Resistor'), findsOneWidget);
        expect(find.text('Component photo'), findsOneWidget);
        expect(find.text('Crop'), findsOneWidget);
        expect(find.text('Back'), findsOneWidget);
        expect(find.text('Got it'), findsOneWidget);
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
              '/storage/emulated/0/DCIM/second_angle.jpg',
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

            // Navigate to slide 2 and verify zero overflow there too
            await tester.tap(
              find.byKey(const Key('new_features_next_done_button')),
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
      },
    );
  });

  group('Dynamic Sample Data & Catalog Tests', () {
    test(
      'FeatureSampleData extracts real component and image basename in memory when present',
      () {
        final ds = DataService();
        ds.components.add(
          Component(
            name: 'ESP32-WROOM-32',
            description: 'Modulo WiFi e Bluetooth',
            cabinet: 2,
            drawer: 'C10',
            drawerZone: 3,
            images: [
              '/storage/emulated/0/DCIM/esp32_front.jpg',
              '/storage/emulated/0/DCIM/esp32_back.jpg',
            ],
          ),
        );

        final l10n = AppLocalizations.fromLocale(const Locale('it'));
        final sample = FeatureSampleData.fromDataService(ds, l10n);

        expect(sample.isRealComponent, isTrue);
        expect(sample.isRealImage, isTrue);
        expect(sample.componentName, equals('ESP32-WROOM-32'));
        expect(sample.photoLabel, equals('esp32_front.jpg'));
        expect(sample.imageCount, equals(2));
      },
    );

    test(
      'FeatureSampleData uses real component name with localized photo fallback when component has no images',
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
        expect(sample.isRealImage, isFalse);
        expect(sample.componentName, equals('Condensatore 100uF'));
        expect(sample.photoLabel, equals(l10n.newFeatureMockPhotoLabel));
        expect(sample.imageCount, equals(1));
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
        expect(itSample.isRealImage, isFalse);
        expect(itSample.componentName, equals(itL10n.newFeatureMockComponent));
        expect(itSample.photoLabel, equals(itL10n.newFeatureMockPhotoLabel));
        expect(itSample.imageCount, equals(1));

        final enL10n = AppLocalizations.fromLocale(const Locale('en'));
        final nullSample = FeatureSampleData.fromDataService(null, enL10n);
        expect(nullSample.isRealComponent, isFalse);
        expect(nullSample.isRealImage, isFalse);
        expect(
          nullSample.componentName,
          equals(enL10n.newFeatureMockComponent),
        );
        expect(nullSample.photoLabel, equals(enL10n.newFeatureMockPhotoLabel));
      },
    );

    testWidgets(
      'NewFeaturesScreen displays real user component and image label when DataService is provided',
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
            images: ['cap_100uf_top.jpg', 'cap_100uf_side.jpg'],
          ),
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<DataService>.value(
            value: ds,
            child: buildTestableWidget(const NewFeaturesScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Slide 1 shows real user component name on cropped result preview
        expect(find.text('Condensatore 100uF'), findsOneWidget);

        // Slide 2 shows real user component name, photo label, and image count
        await tester.tap(find.byKey(const Key('new_features_next_done_button')));
        await tester.pumpAndSettle();

        expect(find.text('Condensatore 100uF'), findsOneWidget);
        expect(find.text('cap_100uf_top.jpg'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
      },
    );

    test('FeaturesCatalog contains exact v1.20.0 slides and removes v1.19.x slides', () {
      expect(FeaturesCatalog.currentCatalogVersion, equals('1.20.0'));
      final features = FeaturesCatalog.getFeatures();
      expect(features.length, equals(2));

      final ids = features.map((f) => f.id).toList();
      expect(ids, equals(['photo_crop_capture', 'photo_crop_existing']));
      expect(ids, isNot(contains('map_highlight_from_tile')));
      expect(ids, isNot(contains('files_view_item_link')));
      expect(ids, isNot(contains('settings_instant_autosave')));
    });
  });
}
