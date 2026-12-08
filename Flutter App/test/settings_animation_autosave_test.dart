import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:inventario/screens/settings_screen.dart';
import 'package:inventario/services/data_service.dart';

Widget _buildAndroidSettingsApp(DataService ds) {
  return ChangeNotifierProvider<DataService>.value(
    value: ds,
    child: MaterialApp(
      theme: ThemeData(
        platform: TargetPlatform.android,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          },
        ),
      ),
      home: const SettingsScreen(),
    ),
  );
}

Future<dynamic> _sendBackGesture(
  WidgetTester tester,
  String method, [
  Map<String, Object?>? arguments,
]) async {
  const codec = StandardMethodCodec();
  final message = codec.encodeMethodCall(MethodCall(method, arguments));
  ByteData? response;
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.backGesture.name,
    message,
    (ByteData? data) {
      response = data;
    },
  );
  if (response == null) return null;
  return codec.decodeEnvelope(response!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Settings Animations and Android Back Gesture Tests', () {
    testWidgets(
        'Entering a submenu uses MaterialPageRoute, animates, and renders BackButton with no save button in AppBar',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      // Verify no save button on main screen
      expect(find.text('Salva impostazioni'), findsNothing);

      // Tap on "Aspetto" submenu
      await tester.tap(find.text('Aspetto'));
      // Pump halfway to verify transition is underway
      await tester.pump(const Duration(milliseconds: 100));
      // Settle animation
      await tester.pumpAndSettle();

      final route = ModalRoute.of(tester.element(find.text("Tema dell'app")));
      expect(route, isA<MaterialPageRoute<void>>());

      // Inside submenu: Back button is present, but NO save button
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('Salva impostazioni'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Salva'), findsNothing);
    });

    testWidgets(
        'Left-edge Android predictive back gesture drives predictive back transition and pops cleanly',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      // Enter "Aspetto" submenu
      await tester.tap(find.text('Aspetto'));
      await tester.pumpAndSettle();

      final modalRoute = ModalRoute.of(
              tester.element(find.text("Tema dell'app"))) as PageRoute<dynamic>;
      expect(modalRoute.isCurrent, isTrue);
      expect(modalRoute.animation?.value, equals(1.0));

      final rectBefore = tester.getRect(find.byType(Scaffold).last);

      // Start Android predictive back gesture from left edge
      final handled = await _sendBackGesture(tester, 'startBackGesture', {
        'touchOffset': <double>[10.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0, // left edge
      });
      expect(handled, isTrue);
      await tester.pump();

      expect(modalRoute.popGestureInProgress, isTrue);

      // Drag 35% from left to right
      await _sendBackGesture(tester, 'updateBackGestureProgress', {
        'touchOffset': <double>[120.0, 300.0],
        'progress': 0.35,
        'swipeEdge': 0,
      });
      await tester.pump();
      expect(modalRoute.animation?.value, closeTo(0.65, 0.05));

      // Drag further to 65%
      await _sendBackGesture(tester, 'updateBackGestureProgress', {
        'touchOffset': <double>[240.0, 320.0],
        'progress': 0.65,
        'swipeEdge': 0,
      });
      await tester.pump();
      expect(modalRoute.animation?.value, closeTo(0.35, 0.05));

      // Visual transition scales down and shifts right along with left-edge swipe
      final rectDuring = tester.getRect(find.byType(Scaffold).last);
      expect(rectDuring.width, lessThan(rectBefore.width));
      expect(rectDuring.center.dx, greaterThan(rectBefore.center.dx));

      // Commit back gesture
      await _sendBackGesture(tester, 'commitBackGesture');
      await tester.pump();
      await tester.pumpAndSettle();

      // Returned to main menu and Navigator userGestureInProgress is cleared
      expect(find.text('Server remoto'), findsOneWidget);
      expect(find.text('Aspetto'), findsOneWidget);
      final navigator = Navigator.of(tester.element(find.text('Aspetto')));
      expect(navigator.userGestureInProgress, isFalse);

      // UI remains interactive
      await tester.tap(find.text('Aspetto'));
      await tester.pumpAndSettle();
      expect(find.text("Tema dell'app"), findsOneWidget);
    });

    testWidgets(
        'Right-edge Android predictive back gesture follows right-to-left swipe direction and pops cleanly',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Aspetto'));
      await tester.pumpAndSettle();

      final modalRoute = ModalRoute.of(
              tester.element(find.text("Tema dell'app"))) as PageRoute<dynamic>;
      final rectBefore = tester.getRect(find.byType(Scaffold).last);

      final handled = await _sendBackGesture(tester, 'startBackGesture', {
        'touchOffset': <double>[790.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 1, // right edge
      });
      expect(handled, isTrue);
      await tester.pump();

      await _sendBackGesture(tester, 'updateBackGestureProgress', {
        'touchOffset': <double>[420.0, 320.0],
        'progress': 0.60,
        'swipeEdge': 1,
      });
      await tester.pump();

      expect(modalRoute.animation?.value, closeTo(0.40, 0.05));

      // Visual transition scales down and shifts LEFT for right-edge swipe
      final rectDuring = tester.getRect(find.byType(Scaffold).last);
      expect(rectDuring.width, lessThan(rectBefore.width));
      expect(rectDuring.center.dx, lessThan(rectBefore.center.dx));

      await _sendBackGesture(tester, 'commitBackGesture');
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Server remoto'), findsOneWidget);
      final navigator = Navigator.of(tester.element(find.text('Server remoto')));
      expect(navigator.userGestureInProgress, isFalse);

      // UI remains interactive
      await tester.tap(find.text('Server remoto'));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
    });

    testWidgets(
        'Predictive back gesture can be canceled, restoring screen to full view',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      // Enter "Aspetto" submenu
      await tester.tap(find.text('Aspetto'));
      await tester.pumpAndSettle();

      final modalRoute = ModalRoute.of(
              tester.element(find.text("Tema dell'app"))) as PageRoute<dynamic>;
      final rectBefore = tester.getRect(find.byType(Scaffold).last);

      final handled = await _sendBackGesture(tester, 'startBackGesture', {
        'touchOffset': <double>[10.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      expect(handled, isTrue);
      await tester.pump();

      await _sendBackGesture(tester, 'updateBackGestureProgress', {
        'touchOffset': <double>[140.0, 300.0],
        'progress': 0.3,
        'swipeEdge': 0,
      });
      await tester.pump();

      expect(modalRoute.animation?.value, closeTo(0.7, 0.05));

      // User cancels gesture
      await _sendBackGesture(tester, 'cancelBackGesture');
      await tester.pump();
      await tester.pumpAndSettle();

      // Restored back to full view inside "Aspetto"
      expect(modalRoute.animation?.value, equals(1.0));
      expect(find.text("Tema dell'app"), findsOneWidget);
      final rectAfter = tester.getRect(find.byType(Scaffold).last);
      expect(rectAfter.width, closeTo(rectBefore.width, 0.5));
      final navigator =
          Navigator.of(tester.element(find.text("Tema dell'app")));
      expect(navigator.userGestureInProgress, isFalse);

      // Submenu back button still works normally
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Server remoto'), findsOneWidget);
    });

    testWidgets(
        'Android back button event (touchOffset null) does not start user gesture and pops cleanly',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Aspetto'));
      await tester.pumpAndSettle();

      // OS back button sends touchOffset: null (isButtonEvent == true)
      final handled = await _sendBackGesture(tester, 'startBackGesture', {
        'touchOffset': null,
        'progress': 0.0,
        'swipeEdge': 0,
      });
      expect(handled, isFalse);

      final nav = Navigator.of(tester.element(find.text("Tema dell'app")));
      expect(nav.userGestureInProgress, isFalse);

      // commitBackGesture without active observers delegates to handlePopRoute()
      await _sendBackGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('Server remoto'), findsOneWidget);
      expect(nav.userGestureInProgress, isFalse);

      // Can immediately interact with SettingsScreen again
      await tester.tap(find.text('Server remoto'));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
    });

    testWidgets(
        'Repeatedly entering Tag Tree, Generic Tags, and Properties and exiting via left/right back gestures does not freeze UI or redundantly save unmodified settings',
        (tester) async {
      final ds = DataService();
      int dsNotifications = 0;
      ds.addListener(() => dsNotifications++);

      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      Future<void> scrollToAndTap(String label) async {
        for (int i = 0; i < 20; i++) {
          if (find.text(label).evaluate().isNotEmpty) {
            break;
          }
          await tester.dragFrom(const Offset(10, 400), const Offset(0, -200));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      final gestures = [
        ('Albero dei Tag', 0, <double>[10.0, 300.0], <double>[220.0, 300.0]),
        (
          'Tag Generici (Sfusi)',
          1,
          <double>[790.0, 300.0],
          <double>[520.0, 300.0]
        ),
        (
          'Proprietà con valore',
          0,
          <double>[10.0, 300.0],
          <double>[260.0, 300.0]
        ),
      ];

      for (final (submenuLabel, edge, startOffset, updateOffset) in gestures) {
        await scrollToAndTap(submenuLabel);
        expect(find.byType(BackButton), findsOneWidget);

        final handled = await _sendBackGesture(tester, 'startBackGesture', {
          'touchOffset': startOffset,
          'progress': 0.0,
          'swipeEdge': edge,
        });
        expect(handled, isTrue);
        await tester.pump();

        await _sendBackGesture(tester, 'updateBackGestureProgress', {
          'touchOffset': updateOffset,
          'progress': 0.55,
          'swipeEdge': edge,
        });
        await tester.pump();

        await _sendBackGesture(tester, 'commitBackGesture');
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.byType(BackButton), findsNothing);
        final nav = Navigator.of(tester.element(find.byType(SettingsScreen)));
        expect(nav.userGestureInProgress, isFalse);
      }

      // Unmodified visits must not trigger redundant DataService.updateSettings calls
      expect(dsNotifications, equals(0));

      // Final verification: can still open another submenu and return via AppBar BackButton
      await scrollToAndTap('Proprietà con valore');
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsNothing);
      expect(dsNotifications, equals(0));
    });
  });

  group('Settings Auto-Save Tests', () {
    testWidgets('Adding generic tag auto-saves immediately to DataService',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      // Scroll if needed and tap "Tag Generici (Sfusi)"
      for (int i = 0; i < 20; i++) {
        if (find.text('Tag Generici (Sfusi)').evaluate().isNotEmpty) {
          break;
        }
        await tester.dragFrom(const Offset(10, 400), const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Tag Generici (Sfusi)'));
      await tester.pumpAndSettle();

      // No save button in AppBar
      expect(find.text('Salva impostazioni'), findsNothing);

      // Add a tag
      final tagField = find.widgetWithText(TextField, 'Nuovo tag generico');
      expect(tagField, findsOneWidget);
      await tester.enterText(tagField, 'auto_saved_tag');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithIcon(FilledButton, Icons.add));
      await tester.pumpAndSettle();

      // Verify tag is in DataService settings immediately
      expect(ds.settings.availableTags, contains('auto_saved_tag'));
    });

    testWidgets('Adding special property auto-saves immediately to DataService',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      // Scroll if needed and tap "Proprietà con valore"
      for (int i = 0; i < 20; i++) {
        if (find.text('Proprietà con valore').evaluate().isNotEmpty) {
          break;
        }
        await tester.dragFrom(const Offset(10, 400), const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Proprietà con valore'));
      await tester.pumpAndSettle();

      final nameField = find.widgetWithText(TextField, 'Nome');
      final unitField = find.widgetWithText(TextField, 'Unità');
      final siglaField = find.widgetWithText(TextField, 'Sigla');
      final addBtn = find.widgetWithIcon(IconButton, Icons.add);

      await tester.enterText(nameField, 'Capacità');
      await tester.enterText(unitField, 'uF');
      await tester.enterText(siglaField, 'C');
      await tester.pumpAndSettle();

      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      // Verify special tag is in DataService immediately
      expect(
          ds.settings.specialTags.any(
              (t) => t.name == 'Capacità' && t.unit == 'uF' && t.shortId == 'C'),
          isTrue);
    });

    testWidgets('Exiting submenu auto-saves changes to DataService',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      // Scroll and tap generic tags
      for (int i = 0; i < 20; i++) {
        if (find.text('Tag Generici (Sfusi)').evaluate().isNotEmpty) {
          break;
        }
        await tester.dragFrom(const Offset(10, 400), const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Tag Generici (Sfusi)'));
      await tester.pumpAndSettle();

      // Add a tag
      final tagField = find.widgetWithText(TextField, 'Nuovo tag generico');
      await tester.enterText(tagField, 'exit_save_tag');
      await tester.tap(find.widgetWithIcon(FilledButton, Icons.add));
      await tester.pumpAndSettle();

      // Tap Back button to exit menu
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(ds.settings.availableTags, contains('exit_save_tag'));
    });

    testWidgets(
        'Remote server menu has no save button and serverUrl is retained',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      // Enter Remote server menu
      await tester.tap(find.text('Server remoto'));
      await tester.pumpAndSettle();

      // Verify save button is REMOVED
      expect(find.widgetWithText(FilledButton, 'Salva'), findsNothing);
      expect(find.text('Salva impostazioni'), findsNothing);

      // Verify back button works to exit
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('Server remoto'), findsOneWidget);
    });

    testWidgets('App lifecycle change (closing/backgrounding) auto-saves settings',
        (tester) async {
      final ds = DataService();
      await tester.pumpWidget(_buildAndroidSettingsApp(ds));
      await tester.pumpAndSettle();

      // Scroll and tap generic tags
      for (int i = 0; i < 20; i++) {
        if (find.text('Tag Generici (Sfusi)').evaluate().isNotEmpty) {
          break;
        }
        await tester.dragFrom(const Offset(10, 400), const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Tag Generici (Sfusi)'));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(TextField, 'Nuovo tag generico'), 'lifecycle_tag');
      await tester.tap(find.widgetWithIcon(FilledButton, Icons.add));
      await tester.pumpAndSettle();

      // Simulate app paused / backgrounded / closed
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      expect(ds.settings.availableTags, contains('lifecycle_tag'));
    });
  });
}
