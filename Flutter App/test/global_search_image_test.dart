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
import 'package:inventario/services/data_service.dart';
import 'package:inventario/widgets/global_search_delegate.dart';
import 'package:inventario/widgets/image_viewer.dart';

Widget _createTestApp(DataService ds, Widget child) {
  return ChangeNotifierProvider<DataService>.value(
    value: ds,
    child: MaterialApp(
      locale: const Locale('it'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File iconImgFile;
  late File secondImgFile;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('global_search_img_test_');

    final iconImg = img.Image(width: 64, height: 64);
    img.fill(iconImg, color: img.ColorRgb8(20, 120, 220));
    iconImgFile = File('${tempDir.path}${Platform.pathSeparator}icon.png');
    await iconImgFile.writeAsBytes(img.encodePng(iconImg), flush: true);

    final secondImg = img.Image(width: 64, height: 64);
    img.fill(secondImg, color: img.ColorRgb8(220, 60, 20));
    secondImgFile = File('${tempDir.path}${Platform.pathSeparator}second.png');
    await secondImgFile.writeAsBytes(img.encodePng(secondImg), flush: true);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('GlobalSearchResultTile main (icon) picture tests', () {
    testWidgets('Displays main (first) image thumbnail when component has images', (tester) async {
      final ds = DataService();
      final comp = Component(
        id: 'comp-with-img',
        name: 'Microcontrollore ESP32',
        description: 'Scheda Wi-Fi + BLE',
        cabinet: 1,
        drawer: 'A1',
        quantity: 5,
        images: [iconImgFile.path, secondImgFile.path],
      );

      final res = GlobalSearchResult(
        inventoryId: 'inv-lab',
        inventoryName: 'Laboratorio',
        component: comp,
      );

      await tester.pumpWidget(
        _createTestApp(
          ds,
          GlobalSearchResultTile(res: res, query: 'ESP32', ds: ds),
        ),
      );
      await tester.pumpAndSettle();

      final thumbFinder = find.byKey(const ValueKey('global_search_image_comp-with-img'));
      expect(thumbFinder, findsOneWidget);

      final imageFinder = find.descendant(
        of: thumbFinder,
        matching: find.byType(Image),
      );
      expect(imageFinder, findsOneWidget);

      final imageWidget = tester.widget<Image>(imageFinder);
      expect(imageWidget.image, isA<FileImage>());
      expect((imageWidget.image as FileImage).file.path, equals(iconImgFile.path));
    });

    testWidgets('Does not display image thumbnail when component has no images', (tester) async {
      final ds = DataService();
      final comp = Component(
        id: 'comp-no-img',
        name: 'Resistore 1k',
        cabinet: 1,
        drawer: 'B2',
        quantity: 20,
      );

      final res = GlobalSearchResult(
        inventoryId: 'inv-lab',
        inventoryName: 'Laboratorio',
        component: comp,
      );

      await tester.pumpWidget(
        _createTestApp(
          ds,
          GlobalSearchResultTile(res: res, query: 'Resistore', ds: ds),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('global_search_image_comp-no-img')), findsNothing);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('Tapping thumbnail opens FullscreenImageViewer with component images and inventoryId', (tester) async {
      final ds = DataService();
      final comp = Component(
        id: 'comp-tap-img',
        name: 'Display OLED',
        cabinet: 1,
        drawer: 'C4',
        quantity: 3,
        images: [iconImgFile.path, secondImgFile.path],
      );

      final res = GlobalSearchResult(
        inventoryId: 'inv-other',
        inventoryName: 'Magazzino Esterno',
        component: comp,
      );

      await tester.pumpWidget(
        _createTestApp(
          ds,
          GlobalSearchResultTile(res: res, query: 'OLED', ds: ds),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('global_search_image_comp-tap-img')));
      await tester.pumpAndSettle();

      final viewerFinder = find.byType(FullscreenImageViewer);
      expect(viewerFinder, findsOneWidget);
      final viewer = tester.widget<FullscreenImageViewer>(viewerFinder);
      expect(viewer.images, equals([iconImgFile.path, secondImgFile.path]));
      expect(viewer.initialIndex, equals(0));
      expect(viewer.inventoryId, equals('inv-other'));
    });

    testWidgets('Displays main image thumbnail for buffer component in global search', (tester) async {
      final ds = DataService();
      final comp = Component(
        id: 'comp-buffer-img',
        name: 'Connettore JST',
        drawer: '',
        quantity: 12,
        images: [iconImgFile.path],
      );

      final res = GlobalSearchResult(
        inventoryId: '_buffer_',
        inventoryName: 'Buffer',
        component: comp,
      );

      await tester.pumpWidget(
        _createTestApp(
          ds,
          GlobalSearchResultTile(res: res, query: 'JST', ds: ds),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('global_search_image_comp-buffer-img')), findsOneWidget);
    });

    for (final (label, size) in [
      ('320x568 small mobile', const Size(320, 568)),
      ('360x800 mobile', const Size(360, 800)),
      ('800x600 tablet', const Size(800, 600)),
    ]) {
      testWidgets('Renders thumbnail with long inventory name and tags without overflow on $label', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ds = DataService();
        final comp = Component(
          id: 'comp-responsive',
          name: 'Condensatore Elettrolitico Low ESR',
          description: 'Condensatore radiale ad alta affidabilità',
          cabinet: 2,
          drawer: 'D5',
          drawerZone: 2,
          quantity: 150,
          tags: ['Condensatori', 'SMD', 'Elettronica'],
          specialTagValues: {'Capacità': '100u'},
          images: [iconImgFile.path],
        );

        final res = GlobalSearchResult(
          inventoryId: 'inv-long',
          inventoryName: 'Laboratorio Elettronica Principale Piano Terra',
          component: comp,
          specialTags: [SpecialTag(name: 'Capacità', unit: 'F', shortId: 'C')],
        );

        await tester.pumpWidget(
          _createTestApp(
            ds,
            ListView(
              children: [
                GlobalSearchResultTile(res: res, query: 'Condensatore', ds: ds),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('global_search_image_comp-responsive')), findsOneWidget);
        expect(find.text('C: 100uF'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
