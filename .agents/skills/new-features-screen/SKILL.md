---
name: new-features-screen
description: >-
  Create or update InventoryApp's post-update "New Features" startup walkthrough
  and contextual in-app feature hints shown after an app update. Use when
  preparing a new Flutter release, bumping the app version with major new
  capabilities, or building/extending the post-update onboarding showcase and
  in-app discovery pointers/spotlights. Enforces strict filtering so only major
  new features that users would otherwise have to discover manually are included.
---

# New Features Startup Screen & Contextual In-App Hints (InventoryApp)

Maintain and extend InventoryApp's post-update discovery system—both the
startup "New Features" walkthrough (`NewFeaturesScreen`, `NewFeaturesService`,
`FeaturesCatalog`) and the paired **contextual in-app feature hints**
(`FeatureHint`, `FeatureHintsService`, `FeatureHintPointer`,
`FeatureHintScrollGuide`, `FeatureHintSpotlight`)—so users learn about major new
workflows on first launch and are guided directly to added/modified actions in
the live UI without interrupting them for bug fixes, minor polish, or
self-evident changes.

For full widget/l10n inventories, mockup templates, contextual hint wiring
patterns, and from-scratch guides, read
[architecture-and-mockups.md](./references/architecture-and-mockups.md).

## 1. Strict Inclusion Gate (Run First)

Before editing any code, inspect changes since the previous walkthrough release
(`FeaturesCatalog.currentCatalogVersion`, e.g., via `git log` / `git diff`).

**Core Rule:** Include **ONLY** new major features that a user would otherwise
have to discover manually—non-obvious gestures, hidden buttons/entry points,
context-menu actions, newly interactive workflows, or major mental-model shifts.
Apply this same strict gate to **both** walkthrough slides and contextual in-app
hints.

Every candidate feature must pass **all three** checks:
1. **Major user-facing capability** — meaningful new workflow, not polish or maintenance.
2. **Requires manual discovery** — an existing user could easily miss it during normal use (hidden gesture, newly tappable badge, context menu, interactive editor, or removed button like instant auto-save).
3. **Explainable at a glance** — fits cleanly into one visual mockup + two concrete steps (and, when tied to an added/modified in-app control, a compact icon/arrow contextual hint).

| Include (Major + Manual Discovery) | Exclude (Never Add to Walkthrough or Hints) |
| :--- | :--- |
| Tapping a position badge (`[1] A1 · 2`) on a component tile or search result to jump to the Map and highlight the exact drawer & zone (`map_highlight_from_tile`) | Bug fixes and crash/freeze fixes (e.g., cross-inventory move fix, Settings predictive-back animation fix) |
| Right-clicking or long-pressing a file in Files and choosing "View item" to jump to the linked component (`files_view_item_link`) | Build, tooling, SDK, or dependency upgrades (e.g., Gradle 9.3.1 bump) |
| Instant auto-save in Settings replacing the manual Save button (`settings_instant_autosave`) | Minor UI tweaks, spacing/icon/color adjustments, or translation typo fixes |
| Interactive photo cropping: dragging corner handles in `ImageCropScreen` on camera capture and tapping Crop (`Icons.crop`) on existing images in `FullscreenImageViewer`, component dialogs, or Files | Self-evident additions with prominent top-level labels/tabs that need no discovery guidance, or internal/backend refactors |

### When NO Features Qualify (Patch / Maintenance Releases)

- **STOP.** Do **not** invent filler slides or filler hints, and do **not** re-trigger the walkthrough or reset contextual hints.
- **Never** leave `FeaturesCatalog.getFeatures()` empty: Settings → About (`settings_new_features_tile`) always allows opening `NewFeaturesScreen`, and an empty list breaks `PageView` and `isLastPage` (`0 == -1`).
- Keep the previous qualifying release's slides and hints in `FeaturesCatalog`, and **do not bump** `FeaturesCatalog.currentCatalogVersion`.
- `NewFeaturesService.shouldShow()` and `FeatureHintsService.syncForCurrentCatalog()` both gate on `FeaturesCatalog.currentCatalogVersion`, so bumping `Flutter App/pubspec.yaml` for a patch release does **not** re-show old slides or reactivate completed hints.

## 2. Existing Architecture Map

| Responsibility | Path | Key Symbols / Keys |
| :--- | :--- | :--- |
| Welcome trigger & persistence | `Flutter App/lib/services/new_features_service.dart` | `NewFeaturesService`, `prefKeyLastSeenVersion` (`'new_features_last_seen_version'`), `prefKeyDontShowOnUpdate` (`'new_features_dont_show_on_update'`), `initPreferences()`, `shouldShow()`, `checkAndPrompt()`, `show()`, `markCurrentVersionSeen()`, `setDontShowOnUpdate()`, `getCurrentAppVersion()`, `versionOverride`, `isShowing`, `isAutoShowDisabledNotifier` |
| Contextual hint models | `Flutter App/lib/models/feature_hint.dart` | `FeatureHint`, `FeatureHintTargetIds` (`componentEditButton`, `componentDialogPhotoCrop`, `componentViewPhotoCrop`, `filesImageCrop`), `FeatureHintIds` (`photoCropCapture`, `photoCropExisting`) |
| Contextual hint lifecycle & slots | `Flutter App/lib/services/feature_hints_service.dart` | `FeatureHintsService`, `prefKeyHintsCatalogVersion` (`'feature_hints_catalog_version'`), `prefKeyCompletedHints` (`'feature_hints_completed_ids'`), `activeHintIdsNotifier`, `syncForCurrentCatalog()`, `completeHint()`, `completeHints()`, `completeHintsForTarget()`, `dismissHint()`, `resetHints()`, `claimVisualSlot()`, `releaseVisualSlot()`, `ownsVisualSlot()`, `visualSlotListenable()`, `resetStateForTesting()`, `activateHintsForTesting()`, `catalogHintsOverride`, `catalogVersionOverride` |
| Reusable hint widgets | `Flutter App/lib/widgets/feature_hint_widgets.dart` | `FeatureHintColors`, `FeatureHintKeys` (`pointerBadgeKey`, `scrollGuideKey`, `spotlightKey`, `spotlightDismissKey`), `FeatureHintPointer`, `FeatureHintScrollGuide`, `FeatureHintSpotlight` |
| Feature catalog, mockups & hints | `Flutter App/lib/services/features_catalog.dart` | `FeaturesCatalog.currentCatalogVersion`, `FeaturesCatalog.getFeatures()`, `FeaturesCatalog.getFeatureHints()`, `AppFeature`, `FeatureSampleData.fromDataService()`, `FeatureSampleData.fallback()` |
| Walkthrough UI | `Flutter App/lib/screens/new_features_screen.dart` | `NewFeaturesScreen`, `_NewFeaturesScreenState`, `PopScope` dismissal, keys: `new_features_skip_button`, `new_features_dont_show_checkbox_tile`, `new_features_dont_show_checkbox`, `new_features_back_button`, `new_features_next_done_button` |
| Wired UI hint anchors (`v1.20.0`) | `Flutter App/lib/widgets/component_tile.dart`, `component_dialog.dart`, `component_view_dialog.dart`, `Flutter App/lib/screens/files_screen.dart` | `componentEditButton` pointer on Edit icon; `componentDialogPhotoCrop` scroll guide + spotlight in Edit dialog; `componentViewPhotoCrop` scroll guide + spotlight in View dialog; `filesImageCrop` pointer + highlighted menu row in Files |
| Startup hook | `Flutter App/lib/screens/home_screen.dart` | `_HomeScreenState.initState()` (`addPostFrameCallback`) calls `await NewFeaturesService.checkAndPrompt(context)` (which syncs `FeatureHintsService` even when the Welcome Screen was already seen) before `UpdateService.checkAndPromptUpdate(context)`, `ds.refreshFromServer()`, and `InventoryChangesService.checkAndPromptChanges(context, ds)`. |
| Settings entry | `Flutter App/lib/screens/settings_screen.dart` | `initState()` calls `NewFeaturesService.initPreferences()` (loads opt-out and syncs hints); `_buildAboutSection()` (`SettingsSubmenu.about`) renders `settings_new_features_tile` (`NewFeaturesService.show(context)`) and `settings_new_features_auto_show_switch` (`NewFeaturesService.setDontShowOnUpdate(!val)`, suppressing or restoring contextual hints too). |
| Version comparison | `Flutter App/lib/services/update_service.dart` | `UpdateService.cleanVersion(String)`, `UpdateService.isNewerVersion(String latest, String current)` |
| Localizations (6 Dart files) | `Flutter App/lib/l10n/app_localizations*.dart` | `app_localizations.dart` (`AppLocalizations`, `context.l10n`) + `_it.dart` (default), `_en.dart` (fallback), `_es.dart`, `_fr.dart`, `_de.dart` (hand-maintained Dart—no `.arb` files) |
| Tests & version | `Flutter App/test/new_features_screen_test.dart`, `Flutter App/test/feature_hints_test.dart`, `Flutter App/pubspec.yaml` | `name: inventario`, `version:` |

## 3. Contextual In-App Hints Design Principles

When a new features drop adds or modifies an action inside a screen or popup,
pair the walkthrough slide with contextual in-app hints that guide the user
step-by-step from the entry point to the new/modified control:

1. **Icons & arrows first — minimal text & distinct warm locator palette:**
   - **Color system (`FeatureHintColors`):** All contextual hints (`FeatureHintPointer`, `FeatureHintScrollGuide`, `FeatureHintSpotlight`, and custom menu highlights such as `FilesScreen`'s `'crop'` row) use `FeatureHintColors.of(context)`—the warm amber/yellow-orange locator palette matching `CabinetMapView` (`0xFFE65100` light / `0xFFFF9800` dark accent with warm surface tints and high-contrast foregrounds)—rather than `colorScheme.primary`, so hints stand out cleanly from regular blue controls.
   - **Entry pointers (`FeatureHintPointer`)** and **off-screen scroll guides (`FeatureHintScrollGuide`)** render **icons and directional arrows only** (zero visible text).
   - **Destination spotlights (`FeatureHintSpotlight`)** use a 2px `FeatureHintColors.accent` border, soft `surfaceTint` wash, a compact `[icon] [↓]` pill, an **optional** ultra-concise 1–3 word `conciseLabel` (reuse existing `AppLocalizations` action names such as `l10n.cropAction` whenever possible), and a tiny `×` dismiss button (`subtleChipBackground` / `subtleChipForeground`). Never write prose bubbles or multi-sentence coach marks.
2. **Multi-step guided flow:**
   - **Step A — Entry pointer:** Highlight the entry button (e.g., Edit icon on `ComponentTile`) with `FeatureHintPointer`. Lists automatically enforce **one single visual slot per `targetId`** via `FeatureHintsService.claimVisualSlot()` with optional `priority` (e.g., `component.images.isNotEmpty ? 1 : 0`) so lists never spam arrows. Offstage `IndexedStack` tabs (like `BufferScreen`) must not claim shared entry-point target IDs that belong to `HomeScreen`.
   - **Step B — Scroll guide (when off-screen):** Inside dialogs/screens with scrollable content, pair a managed `ScrollController` + `GlobalKey` on the destination widget with `FeatureHintScrollGuide`. Whenever the destination is scrolled outside the viewport, a floating `[icon] [⇊ / ⇈]` pill appears at bottom-center or top-center; tapping it smoothly scrolls the feature into view (`Scrollable.ensureVisible`) and auto-hides the pill once visible.
   - **Step C — Destination spotlight & completion:** Wrap the added/modified section in `FeatureHintSpotlight`. Hints persist across launches even after the Welcome Screen is dismissed (`NewFeaturesService.markCurrentVersionSeen()` does **not** clear hints) until the user either **triggers the feature** (`FeatureHintsService.completeHint(...)` / `completeHintsForTarget(...)`) or **taps `×`** on the spotlight.
3. **Test isolation, opt-out & animation safety:**
   - `FeatureHintsService.activeHintIdsNotifier` starts **empty** (`const {}`) before `syncForCurrentCatalog()` runs so isolated widget tests pumping `ComponentTile`, `ComponentDialog`, `ComponentViewDialog`, or `FilesScreen` directly stay 100% unaffected.
   - `NewFeaturesService.setDontShowOnUpdate(true)` immediately suppresses active contextual hints without overwriting `prefKeyHintsCatalogVersion`; toggling back to `false` restores uncompleted hints.
   - **Zero unbounded animations** (`AnimationController.repeat()`) and **zero `OverlayEntry` hacks**—use bounded `TweenAnimationBuilder` only so `tester.pumpAndSettle()` always settles cleanly.
   - `FeatureHintScrollGuide` uses `Stack(fit: StackFit.passthrough)` with **no `LayoutBuilder`** so it is safe inside `AlertDialog.content` (`IntrinsicWidth`). When adding a scroll guide to an `AlertDialog`, remove `AlertDialog(scrollable: true)` and wrap an explicit `SingleChildScrollView(controller: _scrollController, padding: const EdgeInsets.only(top: 8, bottom: 4), ...)` inside `FeatureHintScrollGuide` (the small top padding prevents clipping floating `OutlineInputBorder` labels on the first field).

## 4. Step-by-Step Workflow (Updating for a Qualifying Release)

### Step 1: Select 1–4 Qualifying Features
- Apply the Section 1 gate strictly. Replace the previous release's slides **and** contextual hints with the new release's qualifying set (do not accumulate old releases indefinitely).
- Keep the walkthrough deck tight (**1–4 slides**). A single-slide catalog works cleanly (`0 == totalPages - 1` hides Back and shows Done).
- For each feature, decide:
  - Walkthrough slide: stable snake_case `id`, category pill, title, 1-sentence subtitle, "trigger → result" visual mockup, and 2 actionable steps.
  - Contextual hint(s): whether an existing entry point / dialog / screen control was added or modified and should guide the user in-app via `FeatureHint`.

### Step 2: Extend `FeatureSampleData` (If Needed)
In `Flutter App/lib/services/features_catalog.dart`:
- Extract realistic sample values from the user's in-memory `DataService?` inside `FeatureSampleData.fromDataService(DataService? ds, AppLocalizations l10n)`.
- Keep extraction strictly in-memory (< 0.1 ms, **zero network or disk I/O**).
- Always provide safe localized fallbacks in `FeatureSampleData.fallback(l10n)` and per-field fallbacks when `ds == null || ds.components.isEmpty` (`NewFeaturesScreen.build()` reads `DataService` in a `try/catch` so widget tests without `Provider` still work).
- Avoid hardcoded single-language labels; pass localized strings from `l10n`.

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
- Mockup-only labels: `newFeatureMock<Name>`.
- For contextual hints (`FeatureHint.conciseLabel`), **prefer reusing existing 1–2 word `AppLocalizations` action getters** (e.g., `l10n.cropAction`) or omit `conciseLabel` completely so no unnecessary text or l10n bloat is added.
- Remove obsolete per-feature getters only after verifying zero references remain across `Flutter App/lib/` and `Flutter App/test/`.

### Step 4: Implement Slides, Visual Mockups & Contextual Hints Catalog
1. In `Flutter App/lib/models/feature_hint.dart`:
   - Add any new anchor constants to `FeatureHintTargetIds` and hint IDs to `FeatureHintIds` (remove unused old release hint IDs once replaced in `FeaturesCatalog` and UI widgets).
2. In `Flutter App/lib/services/features_catalog.dart`:
   - Bump `FeaturesCatalog.currentCatalogVersion` to the new release version (e.g., `'1.21.0'`).
   - Replace `FeaturesCatalog.getFeatures()` with the new `AppFeature` list and `_build<Feature>Visual(BuildContext context, FeatureSampleData sample)` builders.
   - Replace `FeaturesCatalog.getFeatureHints()` with the new `FeatureHint` list bound to `currentCatalogVersion` and the corresponding `AppFeature.id`s.
3. Visual mockup design rules:
   - Pure lightweight Flutter widgets—no disk/network loading, no live interactive side effects (e.g., `Switch(onChanged: null)`).
   - Wrap horizontal "trigger → result" compositions (separated by `Icons.arrow_forward_rounded`) in `FittedBox(fit: BoxFit.scaleDown, child: Row(...))` so narrow mobile viewports never overflow.
   - Constrain every user-derived text field with `ConstrainedBox` + `maxLines: 1` + `TextOverflow.ellipsis`.
   - Use theme-aware `Theme.of(context).colorScheme` tokens (`cs.surfaceContainerHighest`, `cs.primaryContainer`, etc.) so light and dark themes both look crisp.

### Step 5: Wire Contextual Hint Anchors & Completion Triggers in UI Widgets
For each new `FeatureHint` in `FeaturesCatalog.getFeatureHints()`:
1. **Entry point(s):** Wrap the entry action button with `FeatureHintPointer(targetId: ..., priority: ..., matchEntryOnly: true)` (or `matchEntryOnly: false` for direct list action targets like `filesImageCrop`). Keep the wrapped button compact for 360px mobile rows.
2. **Scrollable destination container (if target can sit below/above the fold):** Manage & dispose a `ScrollController` and a `GlobalKey`, wrap the `SingleChildScrollView` in `FeatureHintScrollGuide(targetId: ..., targetKey: ..., scrollController: ...)`, and attach `key: targetKey` to the destination `FeatureHintSpotlight`.
3. **Destination feature widget:** Wrap the new/modified section with `FeatureHintSpotlight(key: ..., targetId: ...)`.
4. **Action completion:** When the user activates the new/modified control, call `FeatureHintsService.completeHint(FeatureHintIds.<id>)` (and/or `completeHintsForTarget(...)`) so both the spotlight and entry pointer disappear immediately and persist in `SharedPreferences`.
5. Clean up obsolete hint wrappers from previous releases if they are no longer needed, or keep reusable anchors intact if future releases target the same controls.

### Step 6: Sync Version Tracking & Guard Against Patch Re-Triggers
1. **Keep catalog-version gating intact:**
   - `NewFeaturesService.shouldShow()` compares `UpdateService.cleanVersion(FeaturesCatalog.currentCatalogVersion)` > `UpdateService.cleanVersion(lastSeen)` so patch bumps (e.g. `1.20.1`, `1.20.2`) do **not** re-show `1.20.0` slides.
   - `FeatureHintsService.syncForCurrentCatalog()` compares `prefKeyHintsCatalogVersion` against `FeaturesCatalog.currentCatalogVersion` so only catalog bumps reset `prefKeyCompletedHints` and activate new hints.
   - `NewFeaturesScreen` uses `PopScope` + `_dismissAndMarkSeen()` so Skip, Done, and system back all mark the version seen while leaving contextual hints active.
2. **Sync fallback version strings (4 locations whenever bumping app version):**
   - `Flutter App/pubspec.yaml` (`version:`)
   - `Flutter App/lib/services/new_features_service.dart` (`getCurrentAppVersion()` fallback strings)
   - `Flutter App/lib/screens/new_features_screen.dart` (`_appVersion` initial value)
   - `Flutter App/test/new_features_screen_test.dart` (`PackageInfo.setMockInitialValues(..., version: ...)`)

### Step 7: Extending or Rebuilding the Architecture
- If a qualifying feature needs more than the uniform 4-section card in `_NewFeaturesScreenState._buildFeaturePage`, extend `AppFeature` with optional fields rather than duplicating the screen.
- If creating or porting either the startup screen or the contextual hints subsystem from scratch, follow the complete wiring checklist and templates in [architecture-and-mockups.md](./references/architecture-and-mockups.md).

## 5. Verification Checklist

Update `Flutter App/test/new_features_screen_test.dart` and `Flutter App/test/feature_hints_test.dart` to cover:
- **Catalog & Welcome Screen (`test/new_features_screen_test.dart`):**
  - Exact `FeaturesCatalog.currentCatalogVersion`, slide count, feature `id`s, and paired `FeaturesCatalog.getFeatureHints()` entries & targets.
  - Rendering and page navigation (Next / Back / Skip / Done / system back + opt-out checkbox) in Italian and English locales, light & dark themes, and narrow mobile viewports (`320x568`, `360x800`) with zero overflow.
  - Real vs. fallback `FeatureSampleData` extraction with `ChangeNotifierProvider<DataService>.value`.
  - `NewFeaturesService.shouldShow()` behavior (fresh run, seen, newer catalog, opt-out, patch non-retrigger) and `NewFeaturesService` <-> `FeatureHintsService` sync & opt-out reactivity.
  - `SettingsScreen(initialSubmenu: SettingsSubmenu.about)` tile and switch integration.
- **Contextual In-App Feature Hints (`test/feature_hints_test.dart`):**
  - Inactive by default before `syncForCurrentCatalog()` (preserves unrelated widget test isolation).
  - Catalog drop activation, concurrent startup sync safety, Welcome Screen dismissal preserving active hints across launches, completion persistence in `SharedPreferences`, catalog version bump re-activation, and `setDontShowOnUpdate` opt-out/restore.
  - Single-slot deduplication and priority selection across lists (only ONE icon+arrow pointer with zero visible text).
  - End-to-end multi-step flow on mobile (`390x844`) and desktop (`1280x800`), light & dark themes, EN & IT: entry pointer → open popup → off-screen scroll guide pill → tap to scroll & auto-hide → destination spotlight with concise label → dismiss or trigger action → completion persists and pointer/spotlight disappear.
  - Zero `pumpAndSettle()` hangs and zero `RenderFlex` overflows across all wired screens/dialogs.

Run all checks from `Flutter App/`:

```bash
flutter analyze
flutter test test/feature_hints_test.dart test/new_features_screen_test.dart
flutter test
```

All test suites and analyzer checks on modified/added files must pass cleanly with zero failures.
