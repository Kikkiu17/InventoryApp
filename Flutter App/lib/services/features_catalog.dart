import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../models/component.dart';
import 'data_service.dart';

/// Holds sample data used for rendering dynamic visual examples.
///
/// Extracted purely in memory (< 0.1ms, zero disk or network I/O) with safe
/// localized fallbacks when inventory data is absent.
class FeatureSampleData {
  /// Name of a real user component (preferring one with saved images), or a
  /// localized fallback component name.
  final String componentName;

  /// Display label for a saved photo (basename of an existing image reference
  /// or a localized fallback label).
  final String photoLabel;

  /// Number of images attached to the matched component (or `1` for fallback).
  final int imageCount;

  /// Whether [componentName] came from an in-memory user [Component].
  final bool isRealComponent;

  /// Whether [photoLabel] came from an in-memory image reference.
  final bool isRealImage;

  const FeatureSampleData({
    required this.componentName,
    required this.photoLabel,
    required this.imageCount,
    required this.isRealComponent,
    required this.isRealImage,
  });

  static String _extractPhotoLabel(String rawPath, AppLocalizations l10n) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return l10n.newFeatureMockPhotoLabel;
    final withoutQuery = trimmed.split('?').first.split('#').first;
    final segments = withoutQuery.split(RegExp(r'[/\\]'));
    final basename = segments.isNotEmpty ? segments.last.trim() : '';
    return basename.isNotEmpty ? basename : l10n.newFeatureMockPhotoLabel;
  }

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
    String? firstValidImage;
    int validImageCount = 0;
    Component? firstNamedComp;

    for (final c in ds.components) {
      if (firstNamedComp == null && c.name.trim().isNotEmpty) {
        firstNamedComp = c;
      }
      if (compWithImage == null && c.images.isNotEmpty) {
        final nonEmpty =
            c.images.where((p) => p.trim().isNotEmpty).toList(growable: false);
        if (nonEmpty.isNotEmpty) {
          compWithImage = c;
          firstValidImage = nonEmpty.first;
          validImageCount = nonEmpty.length;
        }
      }
      if (compWithImage != null && firstNamedComp != null) {
        break;
      }
    }

    final selectedComp = compWithImage ?? firstNamedComp;
    final hasRealCompName =
        selectedComp != null && selectedComp.name.trim().isNotEmpty;
    final hasRealImage = compWithImage != null && firstValidImage != null;

    return FeatureSampleData(
      componentName: hasRealCompName
          ? selectedComp.name.trim()
          : l10n.newFeatureMockComponent,
      photoLabel: hasRealImage
          ? _extractPhotoLabel(firstValidImage, l10n)
          : l10n.newFeatureMockPhotoLabel,
      imageCount: hasRealImage ? validImageCount : 1,
      isRealComponent: hasRealCompName,
      isRealImage: hasRealImage,
    );
  }

  /// Default localized mock fallback when inventory is empty.
  factory FeatureSampleData.fallback(AppLocalizations l10n) {
    return FeatureSampleData(
      componentName: l10n.newFeatureMockComponent,
      photoLabel: l10n.newFeatureMockPhotoLabel,
      imageCount: 1,
      isRealComponent: false,
      isRealImage: false,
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
  static const String currentCatalogVersion = '1.20.0';

  /// List of qualifying major discoverable features for the current release.
  static List<AppFeature> getFeatures() {
    return [
      AppFeature(
        id: 'photo_crop_capture',
        category: (l10n) => l10n.newFeatureCameraCropCategory,
        categoryIcon: Icons.camera_alt_outlined,
        title: (l10n) => l10n.newFeatureCameraCropTitle,
        subtitle: (l10n) => l10n.newFeatureCameraCropSubtitle,
        visualBuilder: (context, sample) =>
            _buildCameraCropVisual(context, sample),
        step1Icon: Icons.crop_free_rounded,
        step1Text: (l10n) => l10n.newFeatureCameraCropStep1,
        step2Icon: Icons.check_circle_outline_rounded,
        step2Text: (l10n) => l10n.newFeatureCameraCropStep2,
      ),
      AppFeature(
        id: 'photo_crop_existing',
        category: (l10n) => l10n.newFeatureExistingCropCategory,
        categoryIcon: Icons.crop_rounded,
        title: (l10n) => l10n.newFeatureExistingCropTitle,
        subtitle: (l10n) => l10n.newFeatureExistingCropSubtitle,
        visualBuilder: (context, sample) =>
            _buildExistingCropVisual(context, sample),
        step1Icon: Icons.crop_rounded,
        step1Text: (l10n) => l10n.newFeatureExistingCropStep1,
        step2Icon: Icons.folder_open_outlined,
        step2Text: (l10n) => l10n.newFeatureExistingCropStep2,
      ),
    ];
  }

  /// Slide 1 visual: camera crop editor with dimmed outer scrim, L-bracket
  /// corner handles, and Retry / OK pills → crisp cropped component preview.
  static Widget _buildCameraCropVisual(
    BuildContext context,
    FeatureSampleData sample,
  ) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;

    final cropEditorCard = Container(
      width: 152,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: const Color(0xFF15181E),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 138,
              height: 82,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Stylized desk backdrop surrounding the centered component
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF2B3240),
                          Color(0xFF1E2430),
                        ],
                      ),
                    ),
                  ),
                  // Background clutter outside crop bounds
                  Positioned(
                    left: 8,
                    top: 7,
                    child: Container(
                      width: 18,
                      height: 8,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 7,
                    bottom: 8,
                    child: Container(
                      width: 16,
                      height: 10,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  // Centered component subject inside the crop area
                  Center(
                    child: Container(
                      width: 58,
                      height: 40,
                      decoration: BoxDecoration(
                        color: cs.primaryContainer.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: cs.primary.withValues(alpha: 0.7),
                          width: 1,
                        ),
                      ),
                      child: Icon(
                        Icons.memory_rounded,
                        size: 24,
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                  ),
                  // Dimmed outer crop scrim + L-bracket corner handles
                  CustomPaint(
                    painter: _MockCropOverlayPainter(
                      normalizedCropRect:
                          const Rect.fromLTRB(0.18, 0.15, 0.82, 0.85),
                      accentColor: cs.primary,
                      highlightBottomRight: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white54, width: 1),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.replay, size: 10, color: Colors.white),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          l10n.retry,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                  decoration: BoxDecoration(
                    color: cs.primary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check, size: 10, color: cs.onPrimary),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          l10n.ok,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: cs.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final croppedResultCard = Container(
      width: 112,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: cs.primary.withValues(alpha: 0.55),
          width: 1.5,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            children: [
              Container(
                width: 98,
                height: 68,
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(7),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.memory_rounded,
                  size: 36,
                  color: cs.onPrimaryContainer,
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: cs.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check,
                    size: 10,
                    color: cs.onPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 98),
            child: Text(
              sample.componentName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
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
          cropEditorCard,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Icon(
              Icons.arrow_forward_rounded,
              color: cs.primary,
              size: 24,
            ),
          ),
          croppedResultCard,
        ],
      ),
    );
  }

  /// Slide 2 visual: existing component photo thumbnail with `Icons.crop`
  /// action badge + Files context menu → cropped saved photo preview.
  static Widget _buildExistingCropVisual(
    BuildContext context,
    FeatureSampleData sample,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final existingPhotoTrigger = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Component editor / viewer thumbnail card with Crop icon badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(10),
            border:
                Border.all(color: cs.outlineVariant.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Thumbnail with overlay Icons.crop button
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: cs.secondaryContainer.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.memory_rounded,
                      size: 22,
                      color: cs.onSecondaryContainer,
                    ),
                  ),
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: cs.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: cs.surface, width: 1.5),
                      ),
                      child: Icon(
                        Icons.crop,
                        size: 11,
                        color: cs.onPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 9),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 116),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      sample.componentName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      sample.photoLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9.5,
                        color: theme.hintColor,
                      ),
                    ),
                    if (sample.imageCount > 1) ...[
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.photo_library_outlined,
                            size: 10,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${sample.imageCount}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        // Files tab context menu preview highlighting "Crop"
        Container(
          width: 162,
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(8),
            border:
                Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 6,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(7)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.crop, size: 13, color: cs.onPrimaryContainer),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        l10n.cropAction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.visibility_outlined,
                      size: 12,
                      color: theme.hintColor,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        l10n.seeItem,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: theme.hintColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final updatedResultCard = Container(
      width: 112,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: cs.primary.withValues(alpha: 0.55),
          width: 1.5,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: SizedBox(
              width: 98,
              height: 66,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    color: const Color(0xFF1A1F28),
                    alignment: Alignment.center,
                    child: Container(
                      width: 52,
                      height: 38,
                      decoration: BoxDecoration(
                        color: cs.primaryContainer.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(
                        Icons.memory_rounded,
                        size: 24,
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                  ),
                  CustomPaint(
                    painter: _MockCropOverlayPainter(
                      normalizedCropRect:
                          const Rect.fromLTRB(0.16, 0.14, 0.84, 0.86),
                      accentColor: cs.primary,
                      highlightBottomRight: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: cs.primary,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check, size: 11, color: cs.onPrimary),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    l10n.ok,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      color: cs.onPrimary,
                    ),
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
          existingPhotoTrigger,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Icon(
              Icons.arrow_forward_rounded,
              color: cs.primary,
              size: 24,
            ),
          ),
          updatedResultCard,
        ],
      ),
    );
  }
}

/// Lightweight custom painter mimicking `ImageCropScreen`'s dimmed outer scrim,
/// rule-of-thirds grid, and crisp L-bracket corner handles.
class _MockCropOverlayPainter extends CustomPainter {
  final Rect normalizedCropRect;
  final Color accentColor;
  final bool highlightBottomRight;

  const _MockCropOverlayPainter({
    required this.normalizedCropRect,
    required this.accentColor,
    required this.highlightBottomRight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cropRect = Rect.fromLTRB(
      normalizedCropRect.left * size.width,
      normalizedCropRect.top * size.height,
      normalizedCropRect.right * size.width,
      normalizedCropRect.bottom * size.height,
    );

    // Semi-transparent scrim outside crop bounds
    final scrimPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(cropRect);
    canvas.drawPath(
      scrimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.56),
    );

    // Subtle rule-of-thirds grid
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..strokeWidth = 0.7;
    final thirdW = cropRect.width / 3.0;
    final thirdH = cropRect.height / 3.0;
    for (int i = 1; i <= 2; i++) {
      final x = cropRect.left + thirdW * i;
      canvas.drawLine(
        Offset(x, cropRect.top),
        Offset(x, cropRect.bottom),
        gridPaint,
      );
      final y = cropRect.top + thirdH * i;
      canvas.drawLine(
        Offset(cropRect.left, y),
        Offset(cropRect.right, y),
        gridPaint,
      );
    }

    // Crisp outer border
    canvas.drawRect(
      cropRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // L-bracket corner handles
    final armLen = (cropRect.shortestSide * 0.24).clamp(8.0, 14.0);
    final handlePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.square;
    final activeHandlePaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.square;

    void drawCorner(Offset corner, double dxSign, double dySign, bool active) {
      final path = Path()
        ..moveTo(corner.dx + dxSign * armLen, corner.dy)
        ..lineTo(corner.dx, corner.dy)
        ..lineTo(corner.dx, corner.dy + dySign * armLen);
      canvas.drawPath(path, active ? activeHandlePaint : handlePaint);
    }

    drawCorner(cropRect.topLeft, 1, 1, false);
    drawCorner(cropRect.topRight, -1, 1, false);
    drawCorner(cropRect.bottomLeft, 1, -1, false);
    drawCorner(cropRect.bottomRight, -1, -1, highlightBottomRight);

    if (highlightBottomRight) {
      canvas.drawCircle(
        cropRect.bottomRight,
        6.5,
        Paint()..color = accentColor.withValues(alpha: 0.28),
      );
      canvas.drawCircle(
        cropRect.bottomRight,
        3.0,
        Paint()..color = accentColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MockCropOverlayPainter oldDelegate) {
    return oldDelegate.normalizedCropRect != normalizedCropRect ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.highlightBottomRight != highlightBottomRight;
  }
}
