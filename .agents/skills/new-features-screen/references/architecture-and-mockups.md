# New Features & Contextual Hints Architecture, Mockup Patterns & From-Scratch Guide

Detailed technical reference for InventoryApp's post-update discovery subsystem:
1. Startup "New Features" walkthrough (`NewFeaturesScreen`, `NewFeaturesService`, `FeaturesCatalog`)
2. Contextual in-app feature hints (`FeatureHint`, `FeatureHintsService`, `FeatureHintColors`, `FeatureHintPointer`, `FeatureHintScrollGuide`, `FeatureHintSpotlight`)

Read this file when extending `NewFeaturesScreen` / `AppFeature`, building visual
mockups, adding contextual in-app hint anchors for a new release, updating l10n
keys, or wiring either subsystem from scratch.

---

## 1. Walkthrough Screen Layout & Widget Keys (`new_features_screen.dart`)

`NewFeaturesScreen` is presented as a `fullscreenDialog: true` `MaterialPageRoute`
via `NewFeaturesService.show(context)`.

- **System back handling:** Wrapped in `PopScope(canPop: false, onPopInvokedWithResult: ...)` so system back / predictive back runs `_dismissAndMarkSeen()` (persisting opt-out changes if dirty and marking `currentCatalogVersion` seen without clearing active contextual hints).
- **AppBar:** `automaticallyImplyLeading: false`, title (`l10n.newFeaturesTitle`) +
  version badge pill (`'v$_appVersion'` in `cs.primaryContainer`), Skip action
  (`Key('new_features_skip_button')` -> `_dismissAndMarkSeen()`).
- **Body (`SafeArea` -> `Column`):**
  - `Expanded(PageView)` rendering `_buildFeaturePage(...)` centered in
    `ConstrainedBox(maxWidth: 580)` + `SingleChildScrollView`:
    1. **Category badge pill:** `cs.primaryContainer` rounded pill with `categoryIcon` + `category`.
    2. **Header:** Bold `theme.textTheme.titleLarge` title + muted `bodyMedium` subtitle.
    3. **Visual canvas:** Full-width `Container` (`cs.surface`, radius `16`, padding `14`, subtle border & shadow) hosting `f.visualBuilder(context, sampleData)`.
    4. **2-step guidance box:** Rounded box (`cs.surfaceContainerHighest`, radius `12`) with `_buildStepRow(context, step1Icon, step1Text)`, `Divider(height: 14)`, `_buildStepRow(context, step2Icon, step2Text)`.
  - **Bottom controls (`_buildBottomControls`):**
    - Opt-out checkbox row: `InkWell(key: Key('new_features_dont_show_checkbox_tile'))` +
      `Checkbox(key: Key('new_features_dont_show_checkbox'))` -> persists immediately
      via `NewFeaturesService.setDontShowOnUpdate(...)` (which also suppresses or restores contextual hints).
    - Navigation bar:
      - Back `OutlinedButton.icon(key: Key('new_features_back_button'))` (omitted via `SizedBox.shrink()` on page `0`).
      - Tappable animated dots (`AnimatedContainer`, active width `22`, inactive `8`).
      - Next / Done `FilledButton.icon(key: Key('new_features_next_done_button'))`: advances `PageController` or calls `_dismissAndMarkSeen()` on the last page (`_currentPage == totalPages - 1`).

---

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
- Never load images from disk/network (`Image.file`, `Image.network`) inside mockups; draw lightweight vector/container UI previews (or `CustomPainter` like `_MockCropOverlayPainter`) so widget tests and offline startups stay instant and flake-free.
- Disable interactive controls inside mockups (e.g., `Switch(value: ..., onChanged: null)`).
- Always constrain user-supplied strings (`sample.*`) with `ConstrainedBox` + `maxLines: 1` + `TextOverflow.ellipsis`.
- Use `cs.surfaceContainerHighest` and `color.withValues(alpha: ...)` rather than deprecated APIs.

---

## 3. Contextual In-App Feature Hints Architecture

Contextual hints complement `NewFeaturesScreen` by pointing users directly to
added or modified controls in the live UI using an **icon/arrow-first,
minimal-text** design.

### 3.1 Models (`Flutter App/lib/models/feature_hint.dart`)

- **`FeatureHintTargetIds`** — typed anchor string constants shared between `FeaturesCatalog` and UI widgets:
  - `componentEditButton` (`'component_edit_button'`)
  - `componentDialogPhotoCrop` (`'component_dialog_photo_crop'`)
  - `componentViewPhotoCrop` (`'component_view_photo_crop'`)
  - `filesImageCrop` (`'files_image_crop'`)
- **`FeatureHintIds`** — stable catalog hint IDs persisted on completion:
  - `photoCropCapture` (`'hint_photo_crop_capture'`)
  - `photoCropExisting` (`'hint_photo_crop_existing'`)
- **`FeatureHint`** — immutable definition:
  - `id` (`String`), `catalogVersion` (`String`), `featureId` (`String`, matching `AppFeature.id`)
  - `icon` (`IconData`), `secondaryIcon` (`IconData?`)
  - `conciseLabel` (`String Function(AppLocalizations l10n)?` — optional, 1–3 words max, used sparingly on destination spotlights and as `Tooltip` text)
  - `entryTargetIds` (`List<String>`), `destinationTargetIds` (`List<String>`)
  - Helpers: `targetsEntry(targetId)`, `targetsDestination(targetId)`, `targets(targetId)`.

### 3.2 Lifecycle, Persistence & Visual Slot Service (`Flutter App/lib/services/feature_hints_service.dart`)

- **`SharedPreferences` keys:**
  - `prefKeyHintsCatalogVersion = 'feature_hints_catalog_version'`
  - `prefKeyCompletedHints = 'feature_hints_completed_ids'` (`List<String>`)
- **Reactive state & test isolation:**
  - `ValueNotifier<Set<String>> activeHintIdsNotifier` starts **empty** (`const {}`) until `syncForCurrentCatalog()` runs, keeping unrelated widget tests unaffected.
- **Sync & concurrency safety (`syncForCurrentCatalog()`):**
  - Coalesces concurrent startup calls (e.g., `SettingsScreen.initState()` via `NewFeaturesService.initPreferences()` and `HomeScreen.initState()` post-frame via `NewFeaturesService.checkAndPrompt()`).
  - If opted out (`NewFeaturesService.isDontShowOnUpdateEnabled()` / `isAutoShowDisabled`), sets active hints to `{}` and returns **before** touching `prefKeyHintsCatalogVersion` so toggling opt-out back off later still activates new-version hints.
  - When `savedVersion != currentCatalogVersion`, writes the new version, clears `prefKeyCompletedHints`, and activates all hints for `currentCatalogVersion`.
  - When `savedVersion == currentCatalogVersion`, activates only hints whose `id` is not in `prefKeyCompletedHints`.
  - Dismissing `NewFeaturesScreen` (`NewFeaturesService.markCurrentVersionSeen()`) does **not** touch `prefKeyCompletedHints`, so contextual hints persist across launches until completed or dismissed.
- **Opt-out reactivity:**
  - `NewFeaturesService.setDontShowOnUpdate(true)` calls `FeatureHintsService.clearActiveHintsForOptOut()` synchronously and `handleAutoShowOptOutChanged(true)`.
  - `NewFeaturesService.setDontShowOnUpdate(false)` calls `handleAutoShowOptOutChanged(false)` which re-syncs uncompleted hints.
- **Queries & completion mutations:**
  - `activeHintsForTarget(targetId)`, `activeEntryHintsForTarget(targetId)`, `activeDestinationHintsForTarget(targetId)`
  - `hasActiveHintForTarget(targetId)`, `hasActiveEntryHintForTarget(targetId)`, `hasActiveDestinationHintForTarget(targetId)`
  - `completeHint(hintId)`, `completeHints(hintIds)`, `completeHintsForTarget(targetId)`, `dismissHint(hintId)`, `resetHints()` (writes serialized via `_prefsWriteQueue`).
- **Single-display visual slot registry:**
  - `claimVisualSlot(targetId, token, {int priority = 0})`, `releaseVisualSlot(targetId, token)`, `ownsVisualSlot(targetId, token)`, `currentVisualSlotOwner(targetId)`, `visualSlotListenable(targetId)`.
  - Higher `priority` wins; ties keep the earliest mounted candidate. Notifier updates during build/finalize phases are deferred via `addPostFrameCallback` to avoid `setState during build`.
- **Testing helpers (`@visibleForTesting`):**
  - `resetStateForTesting()`, `activateHintsForTesting(List<FeatureHint>)`, `catalogHintsOverride`, `catalogVersionOverride`.

### 3.3 Reusable Icon-First Widgets (`Flutter App/lib/widgets/feature_hint_widgets.dart`)

All widgets use bounded `TweenAnimationBuilder` animations only (zero
`AnimationController.repeat()`, zero `OverlayEntry` leaks) so
`tester.pumpAndSettle()` always settles cleanly.

- **Warm locator palette (`FeatureHintColors`):**
  - `FeatureHintColors.of(context)` resolves the light/dark warm amber/yellow-orange locator palette matching `CabinetMapView` (instead of `colorScheme.primary`) so discovery cues stand out cleanly from regular blue controls:
    - `accent`: `0xFFE65100` (light) / `0xFFFF9800` (dark)
    - `onAccent`: `Colors.white` (light) / `0xFF231100` (dark)
    - `surfaceTint`: `0xFFFFF8E1` (light) / `0xFFFF9800` at 16% alpha (dark)
    - `subtleChipBackground`: `0xFFFFF3E0` (light) / `0xFF3E2723` (dark)
    - `subtleChipForeground`: `0xFFBF360C` (light) / `0xFFFFE082` (dark)
- **Deterministic widget keys (`FeatureHintKeys`):**
  - `FeatureHintKeys.pointerBadgeKey(targetId)` → `ValueKey('feature_hint_pointer_$targetId')`
  - `FeatureHintKeys.scrollGuideKey(targetId)` → `ValueKey('feature_hint_scroll_guide_$targetId')`
  - `FeatureHintKeys.spotlightKey(targetId)` → `ValueKey('feature_hint_spotlight_$targetId')`
  - `FeatureHintKeys.spotlightDismissKey(targetId)` → `ValueKey('feature_hint_spotlight_dismiss_$targetId')`
- **`FeatureHintPointer`:**
  - Props: `targetId`, `child`, `eligible = true`, `priority = 0`, `arrowDirection = AxisDirection.right`, `matchEntryOnly = false`, `highlightBorderRadius`.
  - Automatically claims a single visual slot per `targetId`; prefers entry hints and falls back to destination hints when `matchEntryOnly == false`.
  - When active & slot-owned: highlights `child` with a crisp `FeatureHintColors.accent` ring + `surfaceTint` fill and places a compact (~38px wide) **`[icon] [arrow]`** pill (`accent` / `onAccent`) next to `child` (**zero visible text**, optional `Tooltip` from `conciseLabel`), without intercepting taps on `child`.
- **`FeatureHintScrollGuide`:**
  - Props: `targetId`, `targetKey` (`GlobalKey`), `scrollController` (`ScrollController`), `child`, `alignment = 0.45`, `pillMargin`.
  - Uses `Stack(fit: StackFit.passthrough)` + `NotificationListener<ScrollMetricsNotification>` + scroll controller listener with **no `LayoutBuilder`** — safe inside `AlertDialog.content` (`IntrinsicWidth`), keeping `child` tree identity invariant so `Form`/scroll state never resets.
  - Checks `targetKey`'s `RenderBox` bounds against the viewport; when off-screen and a destination hint is active, floats a high-contrast `FeatureHintColors.accent` pill (`[icon] [keyboard_double_arrow_down_rounded / up_rounded]` in `onAccent`, **zero visible text**) at bottom-center or top-center.
  - Tapping calls `Scrollable.ensureVisible(targetKey.currentContext!, duration: 300ms, curve: Curves.easeOutCubic, alignment: alignment)` and automatically hides once visible or completed.
- **`FeatureHintSpotlight`:**
  - Props: `targetId`, `child`, `showConciseLabel = true`, `dismissTooltip`, `onDismissed`, `padding = EdgeInsets.all(10)`, `borderRadius = BorderRadius.all(Radius.circular(12))`, `singleSlot = false`, `eligible = true`, `priority = 0`.
  - When active: wraps `child` in a 2px `FeatureHintColors.accent` border + warm `surfaceTint` wash, with a compact top badge `[icon] [secondaryIcon?] [↓] [conciseLabel?]` (`accent` / `onAccent`) + tiny circular `×` button (`subtleChipBackground` / `subtleChipForeground`, `spotlightDismissKey`) that calls `FeatureHintsService.completeHintsForTarget(targetId)`. Returns `child` directly when inactive.

### 3.4 Wiring Patterns for New Releases

**Entry button inside a dense list row (`ComponentTile`, `FilesScreen`):**
```dart
FeatureHintPointer(
  targetId: FeatureHintTargetIds.componentEditButton,
  priority: component.images.isNotEmpty ? 1 : 0,
  arrowDirection: AxisDirection.down,
  matchEntryOnly: true,
  child: IconButton(
    icon: const Icon(Icons.edit_outlined, size: 20),
    onPressed: onEdit,
  ),
)
```
(Use `arrowDirection: AxisDirection.down` in dense rows with thumbnails so the badge sits above the button and preserves horizontal space for titles.)

**Scrollable `AlertDialog` with scroll guide + destination spotlight (`ComponentDialog`, `ComponentViewDialog`):**
```dart
// In State:
final ScrollController _scrollController = ScrollController();
final GlobalKey _featureHintKey = GlobalKey();
// Remember to dispose _scrollController in dispose()!

// In AlertDialog (do NOT set scrollable: true):
content: SizedBox(
  width: double.maxFinite,
  child: FeatureHintScrollGuide(
    targetId: FeatureHintTargetIds.componentDialogPhotoCrop,
    targetKey: _featureHintKey,
    scrollController: _scrollController,
    child: SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ... upper form fields ...
          FeatureHintSpotlight(
            key: _featureHintKey,
            targetId: FeatureHintTargetIds.componentDialogPhotoCrop,
            child: photosSection,
          ),
        ],
      ),
    ),
  ),
),
```

**Completing a hint when the user triggers the action:**
```dart
if (FeatureHintsService.activeHintIds.contains(FeatureHintIds.photoCropExisting)) {
  FeatureHintsService.completeHint(FeatureHintIds.photoCropExisting);
}
```

### 3.5 Current `v1.20.0` Wired Anchors & Triggers

| File | Target ID | Widget / Keys | Completion Trigger |
| :--- | :--- | :--- | :--- |
| `lib/widgets/component_tile.dart` | `componentEditButton` | `FeatureHintPointer(priority: component.images.isNotEmpty ? 1 : 0, arrowDirection: AxisDirection.down, matchEntryOnly: true)` around Edit `IconButton`; badge key `pointerBadgeKey(componentEditButton)` | Completed when destination hints (`photoCropCapture` & `photoCropExisting`) complete |
| `lib/widgets/component_dialog.dart` | `componentDialogPhotoCrop` | `FeatureHintScrollGuide` wrapping `SingleChildScrollView(controller: _scrollController, padding: EdgeInsets.only(top: 8, bottom: 4))` + `FeatureHintSpotlight(key: _photoCropHintKey)` around Photos section; action keys `component_dialog_crop_image_$index`, `component_dialog_add_photo_button`, `component_dialog_camera_option` | Camera option completes `photoCropCapture`; thumbnail/viewer crop completes `photoCropExisting`; spotlight `×` calls `completeHintsForTarget(componentDialogPhotoCrop)` |
| `lib/widgets/component_view_dialog.dart` | `componentViewPhotoCrop` | `FeatureHintScrollGuide` wrapping `SingleChildScrollView(controller: _scrollController)` + `FeatureHintSpotlight(key: _photoCropHintKey)` around Images gallery (omitted for cross-inventory items where `persistTarget == CropPersistTarget.none`); inline button key `component_view_crop_image_$index` | Inline crop button, `FullscreenImageViewer` `onCropImage`, and `cropAndPersistComponentImage` complete `photoCropExisting` + `componentViewPhotoCrop`; spotlight `×` calls `completeHintsForTarget(componentViewPhotoCrop)` |
| `lib/screens/files_screen.dart` | `filesImageCrop` | `FeatureHintPointer(eligible: item.isImage)` around `PopupMenuButton` (`Icons.more_vert`) on the first image row + highlighted `'crop'` `PopupMenuItem` (`FeatureHintColors` warm amber tint + `accent` icon & trailing `Icons.arrow_back_rounded`) | `_cropImageItem` (context menu `'crop'` or `FullscreenImageViewer` crop) completes `filesImageCrop` and `photoCropExisting` |

---

## 4. L10n Key Inventory (`Flutter App/lib/l10n/`)

All 6 Dart files must stay in sync (`app_localizations.dart` + `_it`, `_en`, `_es`, `_fr`, `_de`):

- **Shared chrome & Settings keys (keep intact):**
  - `newFeaturesTitle`, `newFeaturesSubtitle`,
    `newFeaturesSkip`, `newFeaturesNext`, `newFeaturesBack`, `newFeaturesDone`,
    `newFeaturesDontShowForNewVersions`
  - `newFeaturesSettingsTitle`, `newFeaturesSettingsSubtitle`,
    `newFeaturesAutoShowTitle`, `newFeaturesAutoShowSubtitle`
- **Per-feature keys (replace or add per release):**
  - Pattern: `newFeature<Feature>{Category,Title,Subtitle,Step1,Step2}`
  - Current `v1.20.0` sets: `newFeatureCameraCrop*`, `newFeatureExistingCrop*`
- **Mockup & hint keys:**
  - Pattern: `newFeatureMock<Name>` (current `v1.20.0`: `newFeatureMockComponent`, `newFeatureMockPhotoLabel`).
  - Reuse existing short action getters for both mockups and `FeatureHint.conciseLabel` (e.g., `cropAction`, `seeItem`, `retry`, `ok`, `close`, `goToPosition`). Avoid introducing prose strings for contextual hints.

---

## 5. Extending `AppFeature` & `NewFeaturesScreen`

When a new feature needs richer presentation than the standard 4-section card:
- Keep `AppFeature` fields backward-compatible by adding optional parameters
  (e.g., `IconData? step3Icon`, `String Function(AppLocalizations)? step3Text`,
  or `EdgeInsets? visualPadding`) so existing cards require no churn.
- If a visual mockup needs multi-step animation, encapsulate it in a small private
  `StatefulWidget` inside `features_catalog.dart` and dispose its
  `AnimationController` properly—avoid unbounded `repeat()` animations that hang
  `tester.pumpAndSettle()` in `new_features_screen_test.dart` (or guard them with
  bounded durations).

---

## 6. Wiring the Complete Subsystem From Scratch

If recreating or porting this subsystem into a clean module, wire these 8 pieces
in order:

1. **Hint Model (`lib/models/feature_hint.dart`):**
   - Define `FeatureHintTargetIds`, `FeatureHintIds`, and immutable `FeatureHint`.
2. **Hint Service (`lib/services/feature_hints_service.dart`):**
   - Persist `feature_hints_catalog_version` and `feature_hints_completed_ids` in `SharedPreferences`.
   - Start `activeHintIdsNotifier` empty (`const {}`); provide concurrency/opt-out safe `syncForCurrentCatalog()`, completion/dismissal mutations, single-slot registry (`claimVisualSlot`/`releaseVisualSlot`), and `@visibleForTesting` helpers.
3. **Hint Widgets (`lib/widgets/feature_hint_widgets.dart`):**
   - Implement `FeatureHintColors`, `FeatureHintKeys`, `FeatureHintPointer`, `FeatureHintScrollGuide` (`StackFit.passthrough`, no `LayoutBuilder`), and `FeatureHintSpotlight` using bounded animations only.
4. **Welcome Service (`lib/services/new_features_service.dart`):**
   - Persist `new_features_last_seen_version` (`String`) and `new_features_dont_show_on_update` (`bool`) via `SharedPreferences`.
   - Gate `shouldShow()` on: opt-out disabled, `FeaturesCatalog.getFeatures().isNotEmpty`, and `lastSeen == null || UpdateService.isNewerVersion(clean(currentCatalogVersion), clean(lastSeen))`.
   - Sync `FeatureHintsService.syncForCurrentCatalog()` inside `initPreferences()` and `checkAndPrompt()`, and wire `setDontShowOnUpdate()` to `clearActiveHintsForOptOut()` / `handleAutoShowOptOutChanged()`.
5. **Catalog (`lib/services/features_catalog.dart`):**
   - Define `FeatureSampleData` (`fromDataService` + `fallback`), `AppFeature`, and `FeaturesCatalog` (`currentCatalogVersion`, `getFeatures()`, `getFeatureHints()`).
6. **Screen (`lib/screens/new_features_screen.dart`):**
   - `PopScope` + `PageView` walkthrough with AppBar version pill, Skip button, uniform feature card, opt-out checkbox, Back/Dots/Next-or-Done footer, and `markCurrentVersionSeen()` on dismiss.
7. **Startup, Settings & UI Anchors:**
   - `HomeScreen.initState()` post-frame calls `await NewFeaturesService.checkAndPrompt(context)` **first** before update/refresh/changes checks.
   - `SettingsScreen` calls `NewFeaturesService.initPreferences()` in `initState()` and exposes manual reopen + auto-show toggle in `SettingsSubmenu.about`.
   - Wrap entry buttons in `FeatureHintPointer`, scrollable dialogs in `FeatureHintScrollGuide`, and destination feature controls in `FeatureHintSpotlight` + action completion hooks.
8. **Tests (`test/new_features_screen_test.dart` & `test/feature_hints_test.dart`):**
   - Mock `SharedPreferences` and `PackageInfo` in `setUp()`, reset `NewFeaturesService` + `FeatureHintsService.resetStateForTesting()` in `setUp()` and `tearDown()`, and test service persistence, opt-out reactivity, single-slot priority, multi-step scroll-guide + spotlight + completion flows across mobile & desktop viewports, light & dark themes, and EN & IT locales.
