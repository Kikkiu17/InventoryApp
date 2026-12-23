import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../models/component.dart';
import '../models/feature_hint.dart';
import '../widgets/feature_hint_widgets.dart';
import 'data_service.dart';

/// Holds sample data used for rendering dynamic visual examples.
///
/// Extracted purely in memory (< 0.1ms, zero disk or network I/O) with safe
/// localized fallbacks when inventory data is absent.
class FeatureSampleData {
  /// Name of a real user component (preferring one with saved images), or a
  /// localized fallback component name.
  final String componentName;

  /// Whether [componentName] came from an in-memory user [Component].
  final bool isRealComponent;

  const FeatureSampleData({
    required this.componentName,
    required this.isRealComponent,
  });

  /// Extracts real data from [DataService] in memory (< 0.1ms, zero I/O),
  /// falling back to localized sample values if no suitable data exists.
  factory FeatureSampleData.fromDataService(
    DataService? ds,
    AppLocalizations l10n,
  ) {
    if (ds == null || ds.components.isEmpty) {
      return FeatureSampleData.fallback(l10n);
    }

    Component? compWithImage;
    Component? firstNamedComp;

    for (final c in ds.components) {
      final hasName = c.name.trim().isNotEmpty;
      if (firstNamedComp == null && hasName) {
        firstNamedComp = c;
      }
      if (compWithImage == null &&
          hasName &&
          c.images.any((p) => p.trim().isNotEmpty)) {
        compWithImage = c;
      }
      if (compWithImage != null && firstNamedComp != null) {
        break;
      }
    }

    final selectedComp = compWithImage ?? firstNamedComp;
    if (selectedComp == null) {
      return FeatureSampleData.fallback(l10n);
    }

    return FeatureSampleData(
      componentName: selectedComp.name.trim(),
      isRealComponent: true,
    );
  }

  /// Default localized mock fallback when inventory is empty.
  factory FeatureSampleData.fallback(AppLocalizations l10n) {
    return FeatureSampleData(
      componentName: l10n.newFeatureMockComponent,
      isRealComponent: false,
    );
  }
}

/// Represents an individual feature presented in the walkthrough.
class AppFeature {
  final String id;
  final String Function(AppLocalizations l10n) category;
  final IconData categoryIcon;
  final String Function(AppLocalizations l10n) title;
  final String Function(AppLocalizations l10n) subtitle;
  final Widget Function(BuildContext context, FeatureSampleData sample)
      visualBuilder;
  final IconData step1Icon;
  final String Function(AppLocalizations l10n) step1Text;
  final IconData step2Icon;
  final String Function(AppLocalizations l10n) step2Text;

  const AppFeature({
    required this.id,
    required this.category,
    required this.categoryIcon,
    required this.title,
    required this.subtitle,
    required this.visualBuilder,
    required this.step1Icon,
    required this.step1Text,
    required this.step2Icon,
    required this.step2Text,
  });
}

/// Catalog of features organized by version.
class FeaturesCatalog {
  /// The latest version that introduces walkthrough-worthy new features.
  static const String currentCatalogVersion = '1.21.0';

  /// List of qualifying major discoverable features for the current release.
  static List<AppFeature> getFeatures() {
    return [
      AppFeature(
        id: 'contextual_feature_hints',
        category: (l10n) => l10n.newFeatureHintsCategory,
        categoryIcon: Icons.tips_and_updates_outlined,
        title: (l10n) => l10n.newFeatureHintsTitle,
        subtitle: (l10n) => l10n.newFeatureHintsSubtitle,
        visualBuilder: (context, sample) =>
            _buildContextualHintsVisual(context, sample),
        step1Icon: Icons.keyboard_double_arrow_down_rounded,
        step1Text: (l10n) => l10n.newFeatureHintsStep1,
        step2Icon: Icons.check_circle_outline_rounded,
        step2Text: (l10n) => l10n.newFeatureHintsStep2,
      ),
    ];
  }

  /// Contextual in-app feature hints paired with the current catalog release.
  ///
  /// Bound to `1.21.0` so users updating immediately experience the warm amber
  /// contextual pointers, scroll guides, and spotlights live on the crop flows.
  static List<FeatureHint> getFeatureHints() {
    return [
      FeatureHint(
        id: FeatureHintIds.photoCropCapture,
        catalogVersion: currentCatalogVersion,
        featureId: 'contextual_feature_hints',
        icon: Icons.crop_free_rounded,
        conciseLabel: (l10n) => l10n.cropAction,
        entryTargetIds: const [
          FeatureHintTargetIds.componentEditButton,
        ],
        destinationTargetIds: const [
          FeatureHintTargetIds.componentDialogPhotoCrop,
        ],
      ),
      FeatureHint(
        id: FeatureHintIds.photoCropExisting,
        catalogVersion: currentCatalogVersion,
        featureId: 'contextual_feature_hints',
        icon: Icons.crop_rounded,
        conciseLabel: (l10n) => l10n.cropAction,
        entryTargetIds: const [
          FeatureHintTargetIds.componentEditButton,
        ],
        destinationTargetIds: const [
          FeatureHintTargetIds.componentDialogPhotoCrop,
          FeatureHintTargetIds.componentViewPhotoCrop,
          FeatureHintTargetIds.filesImageCrop,
        ],
      ),
    ];
  }

  /// Lightweight "trigger → result" visual illustrating the warm amber
  /// contextual hint system:
  /// - Left card: mini component tile with an amber pointer badge directly
  ///   above an amber-ringed Edit icon button.
  /// - Right card: mini dialog with a floating amber scroll-guide pill pointing
  ///   down into an amber spotlight section with concise action label and `×`.
  static Widget _buildContextualHintsVisual(
    BuildContext context,
    FeatureSampleData sample,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final hintColors = FeatureHintColors.of(context);

    final entryTriggerCard = Container(
      width: 150,
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Mini component thumbnail + name
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.memory_rounded,
                    size: 16,
                    color: cs.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 92),
                  child: Text(
                    sample.componentName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  width: 56,
                  height: 5,
                  decoration: BoxDecoration(
                    color: cs.outlineVariant.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  width: 38,
                  height: 5,
                  decoration: BoxDecoration(
                    color: cs.outlineVariant.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // Amber entry pointer badge directly above amber-ringed Edit icon
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                decoration: BoxDecoration(
                  color: hintColors.accent,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(
                      color: hintColors.accent.withValues(
                        alpha: isDark ? 0.38 : 0.28,
                      ),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.crop_free_rounded,
                      size: 12,
                      color: hintColors.onAccent,
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.arrow_downward_rounded,
                      size: 12,
                      color: hintColors.onAccent,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: hintColors.surfaceTint,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: hintColors.accent,
                    width: 1.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: hintColors.accent.withValues(
                        alpha: isDark ? 0.34 : 0.22,
                      ),
                      blurRadius: 5,
                      spreadRadius: 0.4,
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.edit_outlined,
                  size: 15,
                  color: cs.onSurface,
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final dialogSpotlightCard = Container(
      width: 152,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.5),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Subtle dialog content skeleton lines above the scroll guide
          Row(
            children: [
              Container(
                width: 68,
                height: 6,
                decoration: BoxDecoration(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const Spacer(),
              Container(
                width: 24,
                height: 6,
                decoration: BoxDecoration(
                  color: cs.outlineVariant.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Floating amber scroll-guide pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: hintColors.accent,
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: hintColors.accent.withValues(
                    alpha: isDark ? 0.42 : 0.3,
                  ),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.crop_free_rounded,
                  size: 13,
                  color: hintColors.onAccent,
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_double_arrow_down_rounded,
                  size: 15,
                  color: hintColors.onAccent,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          // Destination amber spotlight box with action pill, label, and × chip
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: hintColors.surfaceTint,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: hintColors.accent,
                width: 1.8,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: hintColors.accent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.crop_free_rounded,
                            size: 10,
                            color: hintColors.onAccent,
                          ),
                          const SizedBox(width: 1.5),
                          Icon(
                            Icons.arrow_downward_rounded,
                            size: 10,
                            color: hintColors.onAccent,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        l10n.cropAction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: hintColors.subtleChipForeground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Container(
                      width: 15,
                      height: 15,
                      decoration: BoxDecoration(
                        color: hintColors.subtleChipBackground,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.close_rounded,
                        size: 10,
                        color: hintColors.subtleChipForeground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Container(
                  width: double.infinity,
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: cs.surface.withValues(alpha: isDark ? 0.45 : 0.8),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: hintColors.accent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.photo_outlined,
                        size: 12,
                        color: hintColors.subtleChipForeground,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: hintColors.accent.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        Icons.crop_rounded,
                        size: 12,
                        color: hintColors.accent,
                      ),
                    ],
                  ),
                ),
              ],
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
          entryTriggerCard,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Icon(
              Icons.arrow_forward_rounded,
              color: hintColors.accent,
              size: 22,
            ),
          ),
          dialogSpotlightCard,
        ],
      ),
    );
  }
}
