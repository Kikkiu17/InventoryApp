---
name: new-features-screen
description: >-
  Create or update InventoryApp's startup "New Features" walkthrough screen shown
  after an app update. Use when preparing a new Flutter release, bumping the app
  version with major new capabilities, or building/extending the post-update
  onboarding showcase. Enforces strict filtering so only major new features that
  users would otherwise have to discover manually are included.
---

# New Features Startup Screen (InventoryApp)

Maintain and extend InventoryApp's post-update "New Features" walkthrough
(`NewFeaturesScreen`, `NewFeaturesService`, `FeaturesCatalog`) so users learn
about major new workflows on first launch after an update—without interrupting
them for bug fixes, minor polish, or self-evident UI changes.

For full widget/l10n inventories, mockup templates, and from-scratch wiring
details, read [architecture-and-mockups.md](./references/architecture-and-mockups.md).

## 1. Strict Inclusion Gate (Run First)

Before editing any code, inspect changes since the previous walkthrough release
(`FeaturesCatalog.currentCatalogVersion`, e.g., via `git log` / `git diff`).

**Core Rule:** Include **ONLY** new major features that a user would otherwise
have to discover manually—non-obvious gestures, hidden buttons/entry points,
context-menu actions, newly interactive workflows, or major mental-model shifts.

Every candidate slide must pass **all three** checks:
1. **Major user-facing capability** — meaningful new workflow, not polish or maintenance.
2. **Requires manual discovery** — an existing user could easily miss it during normal use (hidden gesture, newly tappable badge, context menu, interactive editor, or removed button like instant auto-save).
3. **Explainable at a glance** — fits cleanly into one visual mockup + two concrete steps.

| Include (Major + Manual Discovery) | Exclude (Never Add to Walkthrough) |
| :--- | :--- |
| Tapping a position badge (`[1] A1 · 2`) on a component tile or search result to jump to the Map and highlight the exact drawer & zone (`map_highlight_from_tile`) | Bug fixes and crash/freeze fixes (e.g., cross-inventory move fix, Settings predictive-back animation fix) |
| Right-clicking or long-pressing a file in Files and choosing "View item" to jump to the linked component (`files_view_item_link`) | Build, tooling, SDK, or dependency upgrades (e.g., Gradle 9.3.1 bump) |
| Instant auto-save in Settings replacing the manual Save button (`settings_instant_autosave`) | Minor UI tweaks, spacing/icon/color adjustments, or translation typo fixes |
| Interactive photo cropping: dragging corner handles in `ImageCropScreen` on camera capture and tapping Crop (`Icons.crop`) on existing images in `FullscreenImageViewer` or component dialogs | Self-evident additions with prominent top-level labels/tabs that need no discovery guidance, or internal/backend refactors |

### When NO Features Qualify (Patch / Maintenance Releases)

- **STOP.** Do **not** invent filler slides and do **not** re-trigger the walkthrough.
- **Never** leave `FeaturesCatalog.getFeatures()` empty: Settings → About (`settings_new_features_tile`) always allows opening `NewFeaturesScreen`, and an empty list breaks `PageView` and `isLastPage` (`0 == -1`).
- Keep the previous qualifying release's slides in `FeaturesCatalog.getFeatures()`, and **do not bump** `FeaturesCatalog.currentCatalogVersion`.
- Ensure `NewFeaturesService.shouldShow()` gates on `FeaturesCatalog.currentCatalogVersion` (see Section 3, Step 5) so bumping `Flutter App/pubspec.yaml` for a patch release does **not** re-show old slides.

## 2. Existing Architecture Map

| Responsibility | Path | Key Symbols / Keys |
| :--- | :--- | :--- |
| Trigger & persistence | `Flutter App/lib/services/new_features_service.dart` | `NewFeaturesService`, `prefKeyLastSeenVersion` (`'new_features_last_seen_version'`), `prefKeyDontShowOnUpdate` (`'new_features_dont_show_on_update'`), `shouldShow()`, `checkAndPrompt()`, `show()`, `markCurrentVersionSeen()`, `getCurrentAppVersion()`, `versionOverride`, `isShowing`, `isAutoShowDisabledNotifier` |
| Feature catalog & mockups | `Flutter App/lib/services/features_catalog.dart` | `FeaturesCatalog.currentCatalogVersion`, `FeaturesCatalog.getFeatures()`, `AppFeature`, `FeatureSampleData.fromDataService()`, `FeatureSampleData.fallback()` |
| Walkthrough UI | `Flutter App/lib/screens/new_features_screen.dart` | `NewFeaturesScreen`, `_NewFeaturesScreenState`, keys: `new_features_skip_button`, `new_features_dont_show_checkbox_tile`, `new_features_dont_show_checkbox`, `new_features_back_button`, `new_features_next_done_button` |
| Startup hook | `Flutter App/lib/screens/home_screen.dart` | `_HomeScreenState.initState()` (`addPostFrameCallback`) calls `await NewFeaturesService.checkAndPrompt(context)` before `UpdateService.checkAndPromptUpdate(context)`, `ds.refreshFromServer()`, and `InventoryChangesService.checkAndPromptChanges(context, ds)`. `MainShell` (`Flutter App/lib/main.dart`) mounts `HomeScreen` at tab `0` after `ds.load()`. |
| Settings entry | `Flutter App/lib/screens/settings_screen.dart` | `initState()` calls `NewFeaturesService.initPreferences()`; `_buildAboutSection()` (`SettingsSubmenu.about`) renders `settings_new_features_tile` (`NewFeaturesService.show(context)`) and `settings_new_features_auto_show_switch` (`NewFeaturesService.setDontShowOnUpdate(!val)`) |
| Version comparison | `Flutter App/lib/services/update_service.dart` | `UpdateService.cleanVersion(String)`, `UpdateService.isNewerVersion(String latest, String current)` |
| Localizations (6 Dart files) | `Flutter App/lib/l10n/app_localizations*.dart` | `app_localizations.dart` (`AppLocalizations`, `context.l10n`) + `_it.dart` (default), `_en.dart` (fallback), `_es.dart`, `_fr.dart`, `_de.dart` (hand-maintained Dart—no `.arb` files) |
| Tests & version | `Flutter App/test/new_features_screen_test.dart`, `Flutter App/pubspec.yaml` | `name: inventario`, `version:` |

## 3. Step-by-Step Workflow (Updating for a Qualifying Release)

### Step 1: Select 1–4 Qualifying Slides
- Apply the Section 1 gate strictly. Replace the previous release's slides with the new release's qualifying slides (do not accumulate old releases indefinitely).
- Keep the deck tight (**1–4 slides**). A single-slide catalog works cleanly (`0 == totalPages - 1` hides Back and shows Done).
- For each slide, choose a stable snake_case `id`, a concise category pill, title, 1-sentence subtitle, a "trigger → result" visual mockup, and 2 actionable steps.

### Step 2: Extend `FeatureSampleData` (If Needed)
In `Flutter App/lib/services/features_catalog.dart`:
- Extract realistic sample values from the user's in-memory `DataService?` inside `FeatureSampleData.fromDataService(DataService? ds, AppLocalizations l10n)`.
- Keep extraction strictly in-memory (< 0.1 ms, **zero network or disk I/O**).
- Always provide safe localized fallbacks in `FeatureSampleData.fallback(l10n)` and per-field fallbacks when `ds == null || ds.components.isEmpty` (note `NewFeaturesScreen.build()` reads `DataService` in a `try/catch` so widget tests without `Provider` still work).
- Avoid hardcoded single-language labels (such as `'Foto'` in existing code); pass localized strings from `l10n`.

### Step 3: Add Localized Strings Across All 6 L10n Files
Update the `// New Features Walkthrough` section in **all 6** files under `Flutter App/lib/l10n/`:
1. `app_localizations.dart` (abstract getters)
2. `app_localizations_it.dart` (default locale)
3. `app_localizations_en.dart` (fallback locale)
4. `app_localizations_es.dart`
5. `app_localizations_fr.dart`
6. `app_localizations_de.dart`

Conventions:
- Per-feature getters: `newFeature<Feature>Category`, `newFeature<Feature>Title`, `newFeature<Feature>Subtitle`, `newFeature<Feature>Step1`, `newFeature<Feature>Step2`.
- Mockup-only labels: `newFeatureMock<Name>` (reuse existing `AppLocalizations` getters like `cropAction`, `shareFile`, `goToPosition` whenever they match).
- Remove obsolete per-feature getters only after verifying zero references remain across `Flutter App/lib/` and `Flutter App/test/`.

### Step 4: Implement Slides & Visual Mockups
In `Flutter App/lib/services/features_catalog.dart`:
- Bump `FeaturesCatalog.currentCatalogVersion` to the new release version (e.g., `'1.20.0'`).
- Update `FeaturesCatalog.getFeatures()` with the new `AppFeature` list and `_build<Feature>Visual(BuildContext context, FeatureSampleData sample)` builders.
- Visual mockup design rules:
  - Pure lightweight Flutter widgets—no disk/network loading, no live interactive side effects (e.g., `Switch(onChanged: null)`).
  - Wrap horizontal "trigger → result" compositions (separated by `Icons.arrow_forward_rounded`) in `FittedBox(fit: BoxFit.scaleDown, child: Row(...))` so narrow mobile viewports never overflow.
  - Constrain every user-derived text field with `ConstrainedBox` + `maxLines: 1` + `TextOverflow.ellipsis`.
  - Use theme-aware `Theme.of(context).colorScheme` tokens so light and dark themes both look crisp. Prefer `cs.surfaceContainerHighest` over deprecated `cs.surfaceVariant` in new mockups.

### Step 5: Sync Version Tracking & Guard Against Patch Re-Triggers
Check version tracking carefully across these files:

1. **Prevent non-feature patch releases from re-showing old slides (critical gotcha):**
   Currently, `NewFeaturesService.shouldShow()` compares `UpdateService.cleanVersion(await getCurrentAppVersion())` against `lastSeen`, **ignoring** `FeaturesCatalog.currentCatalogVersion`. That causes bugfix/build patch bumps (e.g. `1.19.1`, `1.19.2`, `1.19.3`) to re-trigger the `1.19.0` walkthrough.
   - To prevent this, gate `NewFeaturesService.shouldShow()` on `FeaturesCatalog.currentCatalogVersion` (and `FeaturesCatalog.getFeatures().isNotEmpty`): compare `UpdateService.cleanVersion(FeaturesCatalog.currentCatalogVersion)` > `UpdateService.cleanVersion(lastSeen)` via `UpdateService.isNewerVersion(...)`.
   - Record `FeaturesCatalog.currentCatalogVersion` (or current version if newer) in `markCurrentVersionSeen()` so dismissing once suppresses re-prompts until `currentCatalogVersion` actually advances.
   - Keep `NewFeaturesScreen` AppBar pill consistent (show `FeaturesCatalog.currentCatalogVersion` or keep `_appVersion` synced with the release version).
2. **Sync fallback version strings (4 locations whenever bumping app version):**
   - `Flutter App/pubspec.yaml` (`version:`)
   - `Flutter App/lib/services/new_features_service.dart` (`getCurrentAppVersion()` fallback strings)
   - `Flutter App/lib/screens/new_features_screen.dart` (`_appVersion` initial value)
   - `Flutter App/test/new_features_screen_test.dart` (`PackageInfo.setMockInitialValues(..., version: ...)`)
3. **Optional dismissal hardening:** Currently only Skip (`new_features_skip_button`) and Done (`new_features_next_done_button`) call `_dismissAndMarkSeen()`; system back/gesture only triggers `dispose()` (`isShowing = false`). Wrap `Scaffold` in `PopScope` if system-back dismissal should also mark the version seen.

### Step 6: Extending or Rebuilding the Screen Architecture
- If a qualifying feature needs more than the uniform 4-section card (category pill → title/subtitle → visual canvas → 2-step box) in `_NewFeaturesScreenState._buildFeaturePage`, extend `AppFeature` with optional fields (e.g., an optional `step3Icon`/`step3Text` or custom footer/visual padding) rather than duplicating the screen.
- If creating or porting the startup screen from scratch in a fresh branch/module, follow the complete wiring checklist and mockup template in [architecture-and-mockups.md](./references/architecture-and-mockups.md).

## 4. Verification

Update `Flutter App/test/new_features_screen_test.dart` to cover:
- New `FeaturesCatalog.currentCatalogVersion`, slide count, and feature `id`s.
- Rendering and page navigation (Next / Back / Skip / Done + opt-out checkbox) in Italian and English locales.
- Real vs. fallback `FeatureSampleData` extraction with `ChangeNotifierProvider<DataService>.value`.
- `NewFeaturesService.shouldShow()` behavior: fresh run, version seen, newer catalog version, opt-out enabled, and **patch-version non-retrigger** when `currentCatalogVersion` is already seen.
- `SettingsScreen(initialSubmenu: SettingsSubmenu.about)` tile and switch integration.

Run all checks from `Flutter App/`:

```bash
flutter analyze
flutter test test/new_features_screen_test.dart
flutter test
```

All commands must pass with zero analyzer issues and zero test failures.
