import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../models/feature_hint.dart';
import '../services/feature_hints_service.dart';

/// Warm amber/yellow-orange color palette for contextual in-app feature hints,
/// matching the drawer locator highlight in `CabinetMapView` so discovery cues
/// stand out clearly from standard blue `colorScheme.primary` controls.
@immutable
class FeatureHintColors {
  /// High-visibility locator accent used for solid hint pills, borders, and
  /// icons (`0xFFE65100` in light mode, `0xFFFF9800` in dark mode).
  final Color accent;

  /// High-contrast foreground for icons and text rendered on top of [accent]
  /// (`Colors.white` in light mode, `0xFF231100` deep espresso in dark mode).
  final Color onAccent;

  /// Soft warm highlight fill for spotlight containers and pointer rings
  /// (`0xFFFFF8E1` in light mode, `0xFFFF9800` at 16% alpha in dark mode).
  final Color surfaceTint;

  /// Warm surface tint for subtle chips such as the spotlight dismiss circle
  /// and highlighted menu rows (`0xFFFFF3E0` in light mode, `0xFF3E2723` in
  /// dark mode).
  final Color subtleChipBackground;

  /// High-contrast warm foreground for icons and text on
  /// [subtleChipBackground] (`0xFFBF360C` in light mode, `0xFFFFE082` in dark
  /// mode).
  final Color subtleChipForeground;

  const FeatureHintColors({
    required this.accent,
    required this.onAccent,
    required this.surfaceTint,
    required this.subtleChipBackground,
    required this.subtleChipForeground,
  });

  /// Light-theme locator palette matching `CabinetMapView`.
  static const FeatureHintColors light = FeatureHintColors(
    accent: Color(0xFFE65100),
    onAccent: Colors.white,
    surfaceTint: Color(0xFFFFF8E1),
    subtleChipBackground: Color(0xFFFFF3E0),
    subtleChipForeground: Color(0xFFBF360C),
  );

  /// Dark-theme locator palette matching `CabinetMapView`.
  static final FeatureHintColors dark = FeatureHintColors(
    accent: const Color(0xFFFF9800),
    onAccent: const Color(0xFF231100),
    surfaceTint: const Color(0xFFFF9800).withValues(alpha: 0.16),
    subtleChipBackground: const Color(0xFF3E2723),
    subtleChipForeground: const Color(0xFFFFE082),
  );

  /// Resolves the light or dark [FeatureHintColors] for [context].
  factory FeatureHintColors.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? dark : light;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FeatureHintColors &&
        other.accent == accent &&
        other.onAccent == onAccent &&
        other.surfaceTint == surfaceTint &&
        other.subtleChipBackground == subtleChipBackground &&
        other.subtleChipForeground == subtleChipForeground;
  }

  @override
  int get hashCode => Object.hash(
        accent,
        onAccent,
        surfaceTint,
        subtleChipBackground,
        subtleChipForeground,
      );
}

/// Deterministic widget keys exposed by the contextual feature-hint widgets
/// for reliable widget and integration testing.
abstract final class FeatureHintKeys {
  static Key pointerBadgeKey(String targetId) =>
      ValueKey<String>('feature_hint_pointer_$targetId');

  static Key scrollGuideKey(String targetId) =>
      ValueKey<String>('feature_hint_scroll_guide_$targetId');

  static Key spotlightKey(String targetId) =>
      ValueKey<String>('feature_hint_spotlight_$targetId');

  static Key spotlightDismissKey(String targetId) =>
      ValueKey<String>('feature_hint_spotlight_dismiss_$targetId');
}

/// Highlights an entry-point or action button with a warm amber/yellow-orange
/// locator ring ([FeatureHintColors]) and an ultra-compact icon + directional
/// arrow badge pointing directly at [child].
///
/// Automatically claims a single visual slot per [targetId] so scrollable lists
/// display at most one indicator (preferring higher [priority] eligible items).
/// Uses zero text labels and zero unbounded repeating animations.
class FeatureHintPointer extends StatefulWidget {
  final String targetId;
  final Widget child;
  final bool eligible;
  final int priority;

  /// Direction the arrow points toward [child].
  ///
  /// Defaults to [AxisDirection.right], placing the compact badge immediately
  /// to the left of [child] pointing right (`→`) at it.
  final AxisDirection arrowDirection;

  /// When `true`, only hints listing [targetId] in `entryTargetIds` activate
  /// this pointer. Defaults to `false`, preferring entry hints and falling back
  /// to destination hints so list action icons (such as `filesImageCrop`) can
  /// reuse [FeatureHintPointer] seamlessly.
  final bool matchEntryOnly;

  /// Optional border radius for the highlight ring around [child].
  final BorderRadius? highlightBorderRadius;

  const FeatureHintPointer({
    super.key,
    required this.targetId,
    required this.child,
    this.eligible = true,
    this.priority = 0,
    this.arrowDirection = AxisDirection.right,
    this.matchEntryOnly = false,
    this.highlightBorderRadius,
  });

  @override
  State<FeatureHintPointer> createState() => _FeatureHintPointerState();
}

class _FeatureHintPointerState extends State<FeatureHintPointer> {
  final Object _slotToken = Object();

  List<FeatureHint> _matchingHints() {
    final entryHints =
        FeatureHintsService.activeEntryHintsForTarget(widget.targetId);
    if (entryHints.isNotEmpty || widget.matchEntryOnly) {
      return entryHints;
    }
    return FeatureHintsService.activeDestinationHintsForTarget(widget.targetId);
  }

  void _syncSlotRegistration() {
    final shouldClaim = widget.eligible && _matchingHints().isNotEmpty;
    if (shouldClaim) {
      FeatureHintsService.claimVisualSlot(
        widget.targetId,
        _slotToken,
        priority: widget.priority,
      );
    } else {
      FeatureHintsService.releaseVisualSlot(widget.targetId, _slotToken);
    }
  }

  void _onActiveHintsChanged() {
    _syncSlotRegistration();
  }

  @override
  void initState() {
    super.initState();
    FeatureHintsService.activeHintIdsNotifier.addListener(
      _onActiveHintsChanged,
    );
    _syncSlotRegistration();
  }

  @override
  void didUpdateWidget(covariant FeatureHintPointer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetId != widget.targetId) {
      FeatureHintsService.releaseVisualSlot(oldWidget.targetId, _slotToken);
      _syncSlotRegistration();
    } else if (oldWidget.eligible != widget.eligible ||
        oldWidget.priority != widget.priority ||
        oldWidget.matchEntryOnly != widget.matchEntryOnly) {
      _syncSlotRegistration();
    }
  }

  @override
  void dispose() {
    FeatureHintsService.activeHintIdsNotifier.removeListener(
      _onActiveHintsChanged,
    );
    FeatureHintsService.releaseVisualSlot(widget.targetId, _slotToken);
    super.dispose();
  }

  IconData _arrowIconFor(AxisDirection direction) {
    switch (direction) {
      case AxisDirection.right:
        return Icons.arrow_forward_rounded;
      case AxisDirection.left:
        return Icons.arrow_back_rounded;
      case AxisDirection.down:
        return Icons.arrow_downward_rounded;
      case AxisDirection.up:
        return Icons.arrow_upward_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: FeatureHintsService.activeHintIdsNotifier,
      builder: (context, _, __) {
        final hints = _matchingHints();
        if (!widget.eligible || hints.isEmpty) {
          return widget.child;
        }

        return ValueListenableBuilder<Object?>(
          valueListenable:
              FeatureHintsService.visualSlotListenable(widget.targetId),
          builder: (context, _, __) {
            if (!FeatureHintsService.ownsVisualSlot(
              widget.targetId,
              _slotToken,
            )) {
              return widget.child;
            }

            final primaryHint = hints.first;
            final theme = Theme.of(context);
            final isDark = theme.brightness == Brightness.dark;
            final colors = FeatureHintColors.of(context);
            final tooltipText = primaryHint.conciseLabel?.call(context.l10n);

            final arrowIcon = _arrowIconFor(widget.arrowDirection);
            final arrowFirst = widget.arrowDirection == AxisDirection.left;

            Widget badgeContent = Container(
              key: FeatureHintKeys.pointerBadgeKey(widget.targetId),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color:
                        colors.accent.withValues(alpha: isDark ? 0.36 : 0.28),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: arrowFirst
                    ? [
                        Icon(arrowIcon, size: 13, color: colors.onAccent),
                        const SizedBox(width: 2),
                        Icon(
                          primaryHint.icon,
                          size: 13,
                          color: colors.onAccent,
                        ),
                      ]
                    : [
                        Icon(
                          primaryHint.icon,
                          size: 13,
                          color: colors.onAccent,
                        ),
                        const SizedBox(width: 2),
                        Icon(arrowIcon, size: 13, color: colors.onAccent),
                      ],
              ),
            );

            if (tooltipText != null && tooltipText.isNotEmpty) {
              badgeContent = Tooltip(
                message: tooltipText,
                child: badgeContent,
              );
            }

            final animatedBadge = TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.85, end: 1.0),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              builder: (context, scale, child) {
                return Opacity(
                  opacity: scale.clamp(0.0, 1.0),
                  child: Transform.scale(scale: scale, child: child),
                );
              },
              child: badgeContent,
            );

            final highlightedChild = DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceTint,
                borderRadius:
                    widget.highlightBorderRadius ?? BorderRadius.circular(10),
                border: Border.all(
                  color: colors.accent,
                  width: 1.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color:
                        colors.accent.withValues(alpha: isDark ? 0.34 : 0.24),
                    blurRadius: 5,
                    spreadRadius: 0.5,
                  ),
                ],
              ),
              child: widget.child,
            );

            switch (widget.arrowDirection) {
              case AxisDirection.right:
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    animatedBadge,
                    const SizedBox(width: 4),
                    highlightedChild,
                  ],
                );
              case AxisDirection.left:
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    highlightedChild,
                    const SizedBox(width: 4),
                    animatedBadge,
                  ],
                );
              case AxisDirection.down:
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    animatedBadge,
                    const SizedBox(height: 4),
                    highlightedChild,
                  ],
                );
              case AxisDirection.up:
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    highlightedChild,
                    const SizedBox(height: 4),
                    animatedBadge,
                  ],
                );
            }
          },
        );
      },
    );
  }
}

enum _ScrollGuideDirection { none, down, up }

/// Wraps a scrollable widget and shows an icon + arrow floating pill whenever a
/// destination hint for [targetId] is active and the widget identified by
/// [targetKey] is currently scrolled outside the visible viewport.
///
/// Safe inside `AlertDialog.content` (`IntrinsicWidth`) — uses
/// `Stack(fit: StackFit.passthrough)` with no `LayoutBuilder`.
class FeatureHintScrollGuide extends StatefulWidget {
  final String targetId;
  final GlobalKey targetKey;
  final ScrollController scrollController;
  final Widget child;
  final double alignment;
  final EdgeInsetsGeometry pillMargin;

  const FeatureHintScrollGuide({
    super.key,
    required this.targetId,
    required this.targetKey,
    required this.scrollController,
    required this.child,
    this.alignment = 0.45,
    this.pillMargin = const EdgeInsets.symmetric(vertical: 8),
  });

  @override
  State<FeatureHintScrollGuide> createState() => _FeatureHintScrollGuideState();
}

class _FeatureHintScrollGuideState extends State<FeatureHintScrollGuide> {
  final GlobalKey _viewportKey = GlobalKey();
  _ScrollGuideDirection _direction = _ScrollGuideDirection.none;
  bool _checkScheduled = false;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onScrollChanged);
    FeatureHintsService.activeHintIdsNotifier.addListener(
      _onActiveHintsChanged,
    );
    _scheduleDirectionCheck();
  }

  @override
  void didUpdateWidget(covariant FeatureHintScrollGuide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scrollController, widget.scrollController)) {
      oldWidget.scrollController.removeListener(_onScrollChanged);
      widget.scrollController.addListener(_onScrollChanged);
    }
    if (oldWidget.targetId != widget.targetId ||
        oldWidget.targetKey != widget.targetKey ||
        !identical(oldWidget.scrollController, widget.scrollController)) {
      _scheduleDirectionCheck();
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScrollChanged);
    FeatureHintsService.activeHintIdsNotifier.removeListener(
      _onActiveHintsChanged,
    );
    super.dispose();
  }

  void _onScrollChanged() {
    _updateDirection();
  }

  void _onActiveHintsChanged() {
    _scheduleDirectionCheck();
  }

  void _scheduleDirectionCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (mounted) {
        _updateDirection();
      }
    });
  }

  _ScrollGuideDirection _computeDirection() {
    if (!FeatureHintsService.hasActiveDestinationHintForTarget(
      widget.targetId,
    )) {
      return _ScrollGuideDirection.none;
    }

    if (widget.scrollController.hasClients) {
      final position = widget.scrollController.position;
      if (position.maxScrollExtent <= 0.5) {
        return _ScrollGuideDirection.none;
      }
    }

    final viewportObj = _viewportKey.currentContext?.findRenderObject();
    final targetObj = widget.targetKey.currentContext?.findRenderObject();
    if (viewportObj is! RenderBox ||
        targetObj is! RenderBox ||
        !viewportObj.attached ||
        !targetObj.attached ||
        !viewportObj.hasSize ||
        !targetObj.hasSize) {
      return _ScrollGuideDirection.none;
    }

    final viewportHeight = viewportObj.size.height;
    if (viewportHeight <= 0) return _ScrollGuideDirection.none;

    final targetTopLeft = targetObj.localToGlobal(
      Offset.zero,
      ancestor: viewportObj,
    );
    final targetTop = targetTopLeft.dy;
    final targetHeight = targetObj.size.height;
    final targetBottom = targetTop + targetHeight;

    final visibleTop = math.max(targetTop, 0.0);
    final visibleBottom = math.min(targetBottom, viewportHeight);
    final visibleHeight = visibleBottom - visibleTop;
    final requiredVisible = math.min(targetHeight * 0.5, 48.0);

    if (visibleHeight >= requiredVisible) {
      return _ScrollGuideDirection.none;
    }

    final targetCenter = targetTop + targetHeight * 0.5;
    final isBelow = targetCenter > viewportHeight * 0.5;

    if (widget.scrollController.hasClients) {
      final position = widget.scrollController.position;
      if (isBelow && position.pixels >= position.maxScrollExtent - 1.0) {
        return _ScrollGuideDirection.none;
      }
      if (!isBelow && position.pixels <= position.minScrollExtent + 1.0) {
        return _ScrollGuideDirection.none;
      }
    }

    return isBelow ? _ScrollGuideDirection.down : _ScrollGuideDirection.up;
  }

  void _updateDirection() {
    final next = _computeDirection();
    if (next != _direction && mounted) {
      setState(() {
        _direction = next;
      });
    }
  }

  Future<void> _scrollToTarget() async {
    final targetCtx = widget.targetKey.currentContext;
    if (targetCtx == null || !targetCtx.mounted) return;
    await Scrollable.ensureVisible(
      targetCtx,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: widget.alignment,
    );
    if (mounted) {
      _updateDirection();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: FeatureHintsService.activeHintIdsNotifier,
      builder: (context, _, __) {
        final activeHints = FeatureHintsService.activeDestinationHintsForTarget(
          widget.targetId,
        );
        final showPill =
            activeHints.isNotEmpty && _direction != _ScrollGuideDirection.none;

        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final colors = FeatureHintColors.of(context);
        final isDown = _direction == _ScrollGuideDirection.down;

        Widget? floatingPill;
        if (showPill) {
          final primaryHint = activeHints.first;
          final tooltipText = primaryHint.conciseLabel?.call(context.l10n);

          Widget pill = Material(
            key: FeatureHintKeys.scrollGuideKey(widget.targetId),
            color: colors.accent,
            elevation: 4,
            shadowColor: colors.accent.withValues(alpha: isDark ? 0.48 : 0.35),
            borderRadius: BorderRadius.circular(999),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _scrollToTarget,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(primaryHint.icon, size: 18, color: colors.onAccent),
                    const SizedBox(width: 6),
                    Icon(
                      isDown
                          ? Icons.keyboard_double_arrow_down_rounded
                          : Icons.keyboard_double_arrow_up_rounded,
                      size: 20,
                      color: colors.onAccent,
                    ),
                  ],
                ),
              ),
            ),
          );

          if (tooltipText != null && tooltipText.isNotEmpty) {
            pill = Tooltip(message: tooltipText, child: pill);
          }

          floatingPill = Positioned(
            left: 0,
            right: 0,
            top: isDown ? null : 0,
            bottom: isDown ? 0 : null,
            child: Padding(
              padding: widget.pillMargin,
              child: Center(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey<_ScrollGuideDirection>(_direction),
                  tween: Tween<double>(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, child) {
                    final dy = (isDown ? 10.0 : -10.0) * (1.0 - t);
                    return Opacity(
                      opacity: t,
                      child: Transform.translate(
                        offset: Offset(0, dy),
                        child: child,
                      ),
                    );
                  },
                  child: pill,
                ),
              ),
            ),
          );
        }

        // Keep Stack + widget.child tree identity invariant across hint state
        // changes so Form/Scrollable children never unmount mid-session.
        return NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            _scheduleDirectionCheck();
            return false;
          },
          child: Stack(
            key: _viewportKey,
            fit: StackFit.passthrough,
            children: [
              widget.child,
              if (floatingPill != null) floatingPill,
            ],
          ),
        );
      },
    );
  }
}

/// Highlights a new or modified feature section at its destination with a warm
/// amber/yellow-orange locator border and wash ([FeatureHintColors]), a compact
/// icon + downward-arrow badge, an optional ultra-concise label, and a one-tap
/// dismiss button.
class FeatureHintSpotlight extends StatefulWidget {
  final String targetId;
  final Widget child;
  final bool showConciseLabel;
  final String? dismissTooltip;
  final VoidCallback? onDismissed;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;

  /// When `true`, claims a single visual slot per [targetId] so repeated items
  /// in a list highlight only one representative widget.
  final bool singleSlot;
  final bool eligible;
  final int priority;

  const FeatureHintSpotlight({
    super.key,
    required this.targetId,
    required this.child,
    this.showConciseLabel = true,
    this.dismissTooltip,
    this.onDismissed,
    this.padding = const EdgeInsets.all(10),
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.singleSlot = false,
    this.eligible = true,
    this.priority = 0,
  });

  @override
  State<FeatureHintSpotlight> createState() => _FeatureHintSpotlightState();
}

class _FeatureHintSpotlightState extends State<FeatureHintSpotlight> {
  final Object _slotToken = Object();

  void _syncSlotRegistration() {
    if (!widget.singleSlot) return;
    final shouldClaim = widget.eligible &&
        FeatureHintsService.hasActiveDestinationHintForTarget(widget.targetId);
    if (shouldClaim) {
      FeatureHintsService.claimVisualSlot(
        widget.targetId,
        _slotToken,
        priority: widget.priority,
      );
    } else {
      FeatureHintsService.releaseVisualSlot(widget.targetId, _slotToken);
    }
  }

  void _onActiveHintsChanged() {
    _syncSlotRegistration();
  }

  @override
  void initState() {
    super.initState();
    FeatureHintsService.activeHintIdsNotifier.addListener(
      _onActiveHintsChanged,
    );
    _syncSlotRegistration();
  }

  @override
  void didUpdateWidget(covariant FeatureHintSpotlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.singleSlot &&
        (!widget.singleSlot || oldWidget.targetId != widget.targetId)) {
      FeatureHintsService.releaseVisualSlot(oldWidget.targetId, _slotToken);
    }
    if (oldWidget.singleSlot != widget.singleSlot ||
        oldWidget.targetId != widget.targetId ||
        oldWidget.eligible != widget.eligible ||
        oldWidget.priority != widget.priority) {
      _syncSlotRegistration();
    }
  }

  @override
  void dispose() {
    FeatureHintsService.activeHintIdsNotifier.removeListener(
      _onActiveHintsChanged,
    );
    if (widget.singleSlot) {
      FeatureHintsService.releaseVisualSlot(widget.targetId, _slotToken);
    }
    super.dispose();
  }

  Future<void> _handleDismiss() async {
    await FeatureHintsService.completeHintsForTarget(widget.targetId);
    widget.onDismissed?.call();
  }

  Widget _buildSpotlightBody(
    BuildContext context,
    List<FeatureHint> hints,
    bool slotOwned,
  ) {
    final isActive = widget.eligible && hints.isNotEmpty && slotOwned;
    if (!isActive) {
      return widget.child;
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = FeatureHintColors.of(context);
    final l10n = context.l10n;

    final primaryHint = hints.first;
    final labelText = widget.showConciseLabel
        ? primaryHint.conciseLabel?.call(l10n)
        : null;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) {
        final clampedT = t.clamp(0.0, 1.0);
        return Container(
          key: FeatureHintKeys.spotlightKey(widget.targetId),
          padding: widget.padding,
          decoration: BoxDecoration(
            color: colors.surfaceTint.withValues(
              alpha: colors.surfaceTint.a * clampedT,
            ),
            borderRadius: widget.borderRadius,
            border: Border.all(
              color: colors.accent.withValues(alpha: clampedT),
              width: 2,
            ),
          ),
          child: child,
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(primaryHint.icon, size: 14, color: colors.onAccent),
                      if (primaryHint.secondaryIcon != null) ...[
                        const SizedBox(width: 3),
                        Icon(
                          primaryHint.secondaryIcon,
                          size: 13,
                          color: colors.onAccent,
                        ),
                      ],
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_downward_rounded,
                        size: 14,
                        color: colors.onAccent,
                      ),
                      if (labelText != null && labelText.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            labelText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: colors.onAccent,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: widget.dismissTooltip ?? l10n.close,
                child: Material(
                  color: colors.subtleChipBackground,
                  shape: CircleBorder(
                    side: BorderSide(
                      color:
                          colors.accent.withValues(alpha: isDark ? 0.55 : 0.4),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: FeatureHintKeys.spotlightDismissKey(widget.targetId),
                    onTap: _handleDismiss,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.close,
                        size: 14,
                        color: colors.subtleChipForeground,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          widget.child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: FeatureHintsService.activeHintIdsNotifier,
      builder: (context, _, __) {
        final hints = FeatureHintsService.activeDestinationHintsForTarget(
          widget.targetId,
        );
        if (!widget.singleSlot) {
          return _buildSpotlightBody(context, hints, true);
        }
        return ValueListenableBuilder<Object?>(
          valueListenable:
              FeatureHintsService.visualSlotListenable(widget.targetId),
          builder: (context, _, __) {
            final slotOwned = FeatureHintsService.ownsVisualSlot(
              widget.targetId,
              _slotToken,
            );
            return _buildSpotlightBody(context, hints, slotOwned);
          },
        );
      },
    );
  }
}
