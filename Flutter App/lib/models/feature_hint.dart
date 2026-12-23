import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';

/// Typed anchor target identifiers used to bind contextual feature hints
/// to UI entry points and destination widgets across releases.
///
/// Add new constants here whenever a future release introduces contextual
/// hints targeting new UI locations.
abstract final class FeatureHintTargetIds {
  /// Entry point on a component tile pointing toward the Edit action button.
  static const String componentEditButton = 'component_edit_button';

  /// Destination inside `ComponentDialog` highlighting the photos / camera /
  /// crop section.
  static const String componentDialogPhotoCrop = 'component_dialog_photo_crop';

  /// Destination inside `ComponentViewDialog` highlighting the photo crop
  /// gallery / action.
  static const String componentViewPhotoCrop = 'component_view_photo_crop';

  /// Destination inside `FilesScreen` highlighting the image crop action.
  static const String filesImageCrop = 'files_image_crop';
}

/// Stable identifiers for catalog-defined contextual feature hints.
abstract final class FeatureHintIds {
  static const String photoCropCapture = 'hint_photo_crop_capture';
  static const String photoCropExisting = 'hint_photo_crop_existing';
}

/// Immutable definition of a contextual in-app hint shown after a new features
/// release drops.
///
/// Hints favor compact icons and directional arrows over prose. Only provide
/// [conciseLabel] when an ultra-short 1–3 word label genuinely clarifies the
/// highlighted destination control.
@immutable
class FeatureHint {
  /// Unique identifier persisted when the user discovers or dismisses the hint.
  final String id;

  /// Catalog version that introduces this hint (matches
  /// `FeaturesCatalog.currentCatalogVersion`).
  final String catalogVersion;

  /// Associated `AppFeature.id` in `FeaturesCatalog`.
  final String featureId;

  /// Primary icon shown inside pointers, scroll guides, and spotlights.
  final IconData icon;

  /// Optional secondary icon paired with [icon] inside spotlights when helpful.
  final IconData? secondaryIcon;

  /// Optional ultra-short localized label (1–3 words max), used sparingly on
  /// destination spotlights or as an accessibility tooltip.
  final String Function(AppLocalizations l10n)? conciseLabel;

  /// Entry-point target IDs (e.g., an Edit button) that lead toward the
  /// new or modified feature.
  final List<String> entryTargetIds;

  /// Destination target IDs where the new or modified feature lives.
  final List<String> destinationTargetIds;

  const FeatureHint({
    required this.id,
    required this.catalogVersion,
    required this.featureId,
    required this.icon,
    this.secondaryIcon,
    this.conciseLabel,
    this.entryTargetIds = const [],
    this.destinationTargetIds = const [],
  });

  bool targetsEntry(String targetId) => entryTargetIds.contains(targetId);

  bool targetsDestination(String targetId) =>
      destinationTargetIds.contains(targetId);

  bool targets(String targetId) =>
      targetsEntry(targetId) || targetsDestination(targetId);
}
