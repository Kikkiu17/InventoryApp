# New Features Architecture, Mockup Patterns & From-Scratch Guide

Detailed reference for InventoryApp's startup "New Features" walkthrough. Read
this file when extending `NewFeaturesScreen` / `AppFeature`, building new visual
mockups, updating all l10n keys, or wiring the feature from scratch.

## 1. Screen Layout & Widget Keys (`new_features_screen.dart`)

`NewFeaturesScreen` is presented as a `fullscreenDialog: true` `MaterialPageRoute`
via `NewFeaturesService.show(context)`.

- **AppBar:** `automaticallyImplyLeading: false`, title (`l10n.newFeaturesTitle`) +
  version badge pill (`'v$_appVersion'` in `cs.primaryContainer`), Skip action
  (`Key('new_features_skip_button')` -> `_dismissAndMarkSeen()`).
- **Body (`SafeArea` -> `Column`):**
  - `Expanded(PageView)` rendering `_buildFeaturePage(...)` centered in
    `ConstrainedBox(maxWidth: 580)` + `SingleChildScrollView`:
    1. **Category badge pill:** `cs.primaryContainer` rounded pill with `categoryIcon` + `category`.
    2. **Header:** Bold `theme.textTheme.titleLarge` title + muted `bodyMedium` subtitle.
    3. **Visual canvas:** Full-width `Container` (`cs.surface`, radius `16`, padding `14`, subtle border & shadow) hosting `f.visualBuilder(context, sampleData)`.
    4. **2-step guidance box:** Rounded box (`radius: 12`) with `_buildStepRow(context, step1Icon, step1Text)`, `Divider(height: 14)`, `_buildStepRow(context, step2Icon, step2Text)`.
  - **Bottom controls (`_buildBottomControls`):**
    - Opt-out checkbox row: `InkWell(key: Key('new_features_dont_show_checkbox_tile'))` +
      `Checkbox(key: Key('new_features_dont_show_checkbox'))` -> persists immediately
      via `NewFeaturesService.setDontShowOnUpdate(...)`.
    - Navigation bar:
      - Back `OutlinedButton.icon(key: Key('new_features_back_button'))` (replaced by `SizedBox(width: 85)` on page `0`).
      - Tappable animated dots (`AnimatedContainer`, active width `22`, inactive `8`).
      - Next / Done `FilledButton.icon(key: Key('new_features_next_done_button'))`: advances `PageController` or calls `_dismissAndMarkSeen()` on the last page (`_currentPage == totalPages - 1`).

## 2. Visual Mockup Pattern (`features_catalog.dart`)

Keep mockups deterministic, instantaneous, and overflow-proof on narrow screens:

```dart
static Widget _buildExampleFlowVisual(
  BuildContext context,
  FeatureSampleData sample,
) {
  final l10n = context.l10n;
  final cs = Theme.of(context).colorScheme;

  final triggerCard = Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.35)),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 140),
      child: Text(
        sample.componentName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
      ),
    ),
  );

  final resultCard = Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: cs.primaryContainer,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.crop, size: 16, color: cs.onPrimaryContainer),
        const SizedBox(width: 6),
        Text(
          l10n.cropAction,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: cs.onPrimaryContainer,
          ),
        ),
      ],
    ),
  );

  return FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        triggerCard,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Icon(Icons.arrow_forward_rounded, color: cs.primary, size: 24),
        ),
        resultCard,
      ],
    ),
  );
}
```

Mockup checklist:
- Never load images from disk/network (`Image.file`, `Image.network`) inside mockups; draw lightweight vector/container UI previews instead so widget tests and offline startups stay instant and flake-free.
- Disable interactive controls inside mockups (e.g., `Switch(value: ..., onChanged: null)`).
- Always constrain user-supplied strings (`sample.*`) with `ConstrainedBox` + `maxLines: 1` + `TextOverflow.ellipsis`.
- Use `cs.surfaceContainerHighest` in new mockups (existing slides still reference deprecated `cs.surfaceVariant`).

## 3. L10n Key Inventory (`Flutter App/lib/l10n/`)

All 6 Dart files must stay in sync (`app_localizations.dart` + `_it`, `_en`, `_es`, `_fr`, `_de`):

- **Shared chrome & Settings keys (keep intact):**
  - `newFeaturesTitle`, `newFeaturesSubtitle` (currently unused in UI),
    `newFeaturesSkip`, `newFeaturesNext`, `newFeaturesBack`, `newFeaturesDone`,
    `newFeaturesDontShowForNewVersions`
  - `newFeaturesSettingsTitle`, `newFeaturesSettingsSubtitle`,
    `newFeaturesAutoShowTitle`, `newFeaturesAutoShowSubtitle`
- **Per-feature keys (replace or add per release):**
  - Pattern: `newFeature<Feature>{Category,Title,Subtitle,Step1,Step2}`
  - Existing 1.19.0 sets: `newFeatureMap*`, `newFeatureFiles*`, `newFeatureSettings*`
- **Mockup keys:**
  - Pattern: `newFeatureMock<Name>` (existing: `newFeatureMockResistor`,
    `newFeatureMockFile`, `newFeatureMockViewItem`, `newFeatureMockAutoSaved`)
  - Reuse existing `AppLocalizations` getters when appropriate (e.g., `shareFile`,
    `goToPosition`, `themeDark`, `useRemoteServer`, `cropAction`).

## 4. Extending `AppFeature` & `NewFeaturesScreen`

When a new feature needs richer presentation than the standard 4-section card:
- Keep `AppFeature` fields backward-compatible by adding optional parameters
  (e.g., `IconData? step3Icon`, `String Function(AppLocalizations)? step3Text`,
  or `EdgeInsets? visualPadding`) so existing cards require no churn.
- If a visual mockup needs multi-step animation, encapsulate it in a small private
  `StatefulWidget` inside `features_catalog.dart` and dispose its
  `AnimationController` properly—avoid unbounded `repeat()` animations that hang
  `tester.pumpAndSettle()` in `new_features_screen_test.dart` (or guard them with
  bounded durations).

## 5. Wiring a "New Features" Startup Screen From Scratch

If recreating or porting this subsystem into a clean module, wire these 6 pieces
in order:

1. **Service (`new_features_service.dart`):**
   - Persist `new_features_last_seen_version` (`String`) and `new_features_dont_show_on_update` (`bool`) via `SharedPreferences`.
   - Maintain a static `isShowing` re-entrancy guard and `ValueNotifier<bool> isAutoShowDisabledNotifier` for reactive Settings UI.
   - Gate `shouldShow()` on: opt-out disabled, `FeaturesCatalog.getFeatures().isNotEmpty`, and `lastSeen == null || UpdateService.isNewerVersion(UpdateService.cleanVersion(FeaturesCatalog.currentCatalogVersion), UpdateService.cleanVersion(lastSeen))`.
   - Provide `checkAndPrompt(BuildContext)` (checks `shouldShow()` + `context.mounted`) and `show(BuildContext)` (pushes `MaterialPageRoute(fullscreenDialog: true)` unconditionally for Settings).
2. **Catalog (`features_catalog.dart`):**
   - Define `FeatureSampleData` (`fromDataService` + `fallback`), `AppFeature`, and `FeaturesCatalog` (`currentCatalogVersion` + `getFeatures()`).
3. **Screen (`new_features_screen.dart`):**
   - `PageView` walkthrough with AppBar version pill, Skip button, uniform feature card, opt-out checkbox, Back/Dots/Next-or-Done footer, and `markCurrentVersionSeen()` on dismiss (optionally also via `PopScope` on system back).
4. **Startup Hook (`home_screen.dart` via `main.dart`):**
   - Ensure `DataService.load()` finishes before `runApp()`.
   - In `_HomeScreenState.initState()`, schedule `WidgetsBinding.instance.addPostFrameCallback` and `await NewFeaturesService.checkAndPrompt(context)` **first**, checking `if (!mounted) return;` before `UpdateService.checkAndPromptUpdate(context)`, `ds.refreshFromServer()`, and `InventoryChangesService.checkAndPromptChanges(context, ds)`.
5. **Settings Integration (`settings_screen.dart`):**
   - Call `NewFeaturesService.initPreferences()` in `initState()`.
   - In `_buildAboutSection()` (`SettingsSubmenu.about`), expose a manual reopen `ListTile` (`NewFeaturesService.show(context)`) and an auto-show `SwitchListTile` bound to `!NewFeaturesService.isAutoShowDisabled`.
6. **Tests (`test/new_features_screen_test.dart`):**
   - Mock `SharedPreferences` and `PackageInfo` in `setUp()`, reset `NewFeaturesService.isShowing = false`, and verify service logic, multi-locale rendering, page navigation, opt-out persistence, Settings controls, and `FeatureSampleData` real + fallback paths.
