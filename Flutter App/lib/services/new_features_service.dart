import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../screens/new_features_screen.dart';
import 'feature_hints_service.dart';
import 'features_catalog.dart';
import 'update_service.dart';

class NewFeaturesService {
  static const String prefKeyLastSeenVersion = 'new_features_last_seen_version';
  static const String prefKeyDontShowOnUpdate =
      'new_features_dont_show_on_update';

  static final ValueNotifier<bool> isAutoShowDisabledNotifier =
      ValueNotifier<bool>(false);

  static bool get isAutoShowDisabled => isAutoShowDisabledNotifier.value;

  /// Whether the screen is currently open
  static bool isShowing = false;

  /// Loads initial preferences into reactive notifier and syncs contextual
  /// feature hints for the current catalog.
  static Future<void> initPreferences() async {
    await isDontShowOnUpdateEnabled();
    await FeatureHintsService.syncForCurrentCatalog();
  }

  /// Whether the user opted out of showing new features screen on updates
  static Future<bool> isDontShowOnUpdateEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final val = prefs.getBool(prefKeyDontShowOnUpdate) ?? false;
      isAutoShowDisabledNotifier.value = val;
      return val;
    } catch (_) {
      return false;
    }
  }

  /// Sets or clears the opt-out preference for showing on updates
  static Future<void> setDontShowOnUpdate(bool value) async {
    isAutoShowDisabledNotifier.value = value;
    if (value) {
      FeatureHintsService.clearActiveHintsForOptOut();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefKeyDontShowOnUpdate, value);
    } catch (_) {}
    await FeatureHintsService.handleAutoShowOptOutChanged(value);
  }

  /// Gets the last version for which new features were seen or dismissed
  static Future<String?> getLastSeenVersion() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(prefKeyLastSeenVersion);
    } catch (_) {
      return null;
    }
  }

  /// Marks the given version (or the newer of current app version and
  /// [FeaturesCatalog.currentCatalogVersion]) as seen
  static Future<void> markCurrentVersionSeen([String? version]) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String ver;
      if (version != null) {
        ver = version;
      } else {
        final current = await getCurrentAppVersion();
        final cleanCurrent = UpdateService.cleanVersion(current);
        final cleanCatalog =
            UpdateService.cleanVersion(FeaturesCatalog.currentCatalogVersion);
        ver = UpdateService.isNewerVersion(cleanCatalog, cleanCurrent)
            ? FeaturesCatalog.currentCatalogVersion
            : current;
      }
      await prefs.setString(prefKeyLastSeenVersion, ver);
    } catch (_) {}
  }

  static String? versionOverride;

  /// Gets the current running application version
  static Future<String> getCurrentAppVersion() async {
    if (versionOverride != null) return versionOverride!;
    try {
      final info = await PackageInfo.fromPlatform();
      return info.version.isNotEmpty ? info.version : '1.21.0';
    } catch (_) {
      return '1.21.0';
    }
  }

  /// Determines if the new features screen should be shown automatically.
  ///
  /// Gated on [FeaturesCatalog.currentCatalogVersion] so patch or maintenance
  /// releases that do not advance the catalog do not re-trigger old slides.
  static Future<bool> shouldShow() async {
    final dontShow = await isDontShowOnUpdateEnabled();
    if (dontShow) return false;

    if (FeaturesCatalog.getFeatures().isEmpty) return false;

    final lastSeen = await getLastSeenVersion();
    if (lastSeen == null) {
      // First time running with this feature: show to inform user
      return true;
    }

    final cleanCatalog =
        UpdateService.cleanVersion(FeaturesCatalog.currentCatalogVersion);
    final cleanLastSeen = UpdateService.cleanVersion(lastSeen);

    return UpdateService.isNewerVersion(cleanCatalog, cleanLastSeen);
  }

  /// Automatically prompts the new features screen on app startup if applicable
  /// and keeps contextual feature hints synced even after the welcome screen
  /// has been dismissed.
  static Future<void> checkAndPrompt(BuildContext context) async {
    await FeatureHintsService.syncForCurrentCatalog();
    if (isShowing) return;
    final should = await shouldShow();
    if (should && context.mounted) {
      await show(context);
    }
  }

  /// Opens the new features screen
  static Future<void> show(BuildContext context) async {
    if (isShowing) return;
    isShowing = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => const NewFeaturesScreen(),
        ),
      );
    } finally {
      isShowing = false;
    }
  }
}
