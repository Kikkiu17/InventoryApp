import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/feature_hint.dart';
import 'features_catalog.dart';
import 'new_features_service.dart';

class _VisualSlotCandidate {
  final Object token;
  int priority;
  final int order;

  _VisualSlotCandidate({
    required this.token,
    required this.priority,
    required this.order,
  });
}

/// Manages lifecycle, persistence, opt-out reactivity, and single-slot visual
/// deduplication for contextual in-app feature hints.
///
/// By default (before [syncForCurrentCatalog] runs), [activeHintIdsNotifier] is
/// empty so isolated widget tests that pump screens/widgets directly without
/// startup sync remain unaffected.
class FeatureHintsService {
  static const String prefKeyHintsCatalogVersion =
      'feature_hints_catalog_version';
  static const String prefKeyCompletedHints = 'feature_hints_completed_ids';

  /// Currently active (uncompleted and non-opted-out) contextual hint IDs.
  static final ValueNotifier<Set<String>> activeHintIdsNotifier =
      ValueNotifier<Set<String>>(const {});

  static Set<String> get activeHintIds => activeHintIdsNotifier.value;

  @visibleForTesting
  static List<FeatureHint>? catalogHintsOverride;

  @visibleForTesting
  static String? catalogVersionOverride;

  // Monotonic epochs guard against concurrent startup syncs and opt-out races.
  static int _stateEpoch = 0;
  static int _resetEpoch = 0;
  static Future<void>? _inFlightSync;
  static int _inFlightSyncEpoch = -1;
  static Future<void> _prefsWriteQueue = Future<void>.value();

  // Single-display visual slot registry per targetId.
  static final Map<String, List<_VisualSlotCandidate>> _slotCandidates = {};
  static final Map<String, Object?> _slotWinners = {};
  static final Map<String, ValueNotifier<Object?>> _slotNotifiers = {};
  static final Set<String> _dirtySlotTargets = {};
  static bool _slotFlushScheduled = false;
  static int _slotOrderCounter = 0;

  static String get _currentCatalogVersion =>
      catalogVersionOverride ?? FeaturesCatalog.currentCatalogVersion;

  static List<FeatureHint> _allHints() =>
      catalogHintsOverride ?? FeaturesCatalog.getFeatureHints();

  /// Synchronizes active contextual hints against [SharedPreferences] and
  /// `FeaturesCatalog.currentCatalogVersion`.
  ///
  /// Safe to call concurrently at startup (e.g., from both `SettingsScreen`
  /// and `HomeScreen`): concurrent calls coalesce, and stale writes are
  /// discarded if opt-out or completion state changes mid-flight.
  static Future<void> syncForCurrentCatalog() {
    if (_inFlightSync != null && _inFlightSyncEpoch == _stateEpoch) {
      return _inFlightSync!;
    }
    final capturedEpoch = _stateEpoch;
    late final Future<void> future;
    future = _performSync(capturedEpoch).whenComplete(() {
      if (identical(_inFlightSync, future)) {
        _inFlightSync = null;
      }
    });
    _inFlightSync = future;
    _inFlightSyncEpoch = capturedEpoch;
    return future;
  }

  static Future<void> _performSync(int capturedEpoch) async {
    final dontShow = await NewFeaturesService.isDontShowOnUpdateEnabled();
    if (_stateEpoch != capturedEpoch) return;

    if (dontShow || NewFeaturesService.isAutoShowDisabled) {
      // Return early BEFORE touching prefKeyHintsCatalogVersion so re-enabling
      // auto-show later still activates new-version hints.
      activeHintIdsNotifier.value = const {};
      return;
    }

    final currentVersion = _currentCatalogVersion;
    final hintsForVersion = _allHints()
        .where((h) => h.catalogVersion == currentVersion)
        .toList(growable: false);

    if (hintsForVersion.isEmpty) {
      activeHintIdsNotifier.value = const {};
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      if (_stateEpoch != capturedEpoch ||
          NewFeaturesService.isAutoShowDisabled) {
        return;
      }

      // Re-verify persisted opt-out after await to prevent opt-out races.
      if (prefs.getBool(NewFeaturesService.prefKeyDontShowOnUpdate) ?? false) {
        activeHintIdsNotifier.value = const {};
        return;
      }

      final savedVersion = prefs.getString(prefKeyHintsCatalogVersion);

      if (savedVersion != currentVersion) {
        await prefs.setString(prefKeyHintsCatalogVersion, currentVersion);
        await prefs.setStringList(prefKeyCompletedHints, const []);
        if (_stateEpoch != capturedEpoch ||
            NewFeaturesService.isAutoShowDisabled) {
          return;
        }
        activeHintIdsNotifier.value = Set<String>.unmodifiable(
          hintsForVersion.map((h) => h.id),
        );
        return;
      }

      final completed =
          (prefs.getStringList(prefKeyCompletedHints) ?? const []).toSet();
      if (_stateEpoch != capturedEpoch ||
          NewFeaturesService.isAutoShowDisabled) {
        return;
      }
      activeHintIdsNotifier.value = Set<String>.unmodifiable(
        hintsForVersion
            .where((h) => !completed.contains(h.id))
            .map((h) => h.id),
      );
    } catch (_) {
      if (_stateEpoch == capturedEpoch) {
        activeHintIdsNotifier.value = const {};
      }
    }
  }

  /// Synchronously suppresses active hints when the user opts out.
  static void clearActiveHintsForOptOut() {
    _stateEpoch++;
    activeHintIdsNotifier.value = const {};
  }

  /// Reacts to changes in `NewFeaturesService.setDontShowOnUpdate`.
  static Future<void> handleAutoShowOptOutChanged(bool optedOut) async {
    if (optedOut) {
      clearActiveHintsForOptOut();
      return;
    }
    _stateEpoch++;
    await syncForCurrentCatalog();
  }

  /// All active hints associated with [targetId] (either as entry or
  /// destination).
  static List<FeatureHint> activeHintsForTarget(String targetId) {
    final activeIds = activeHintIdsNotifier.value;
    if (activeIds.isEmpty) return const [];
    return _allHints()
        .where((h) => activeIds.contains(h.id) && h.targets(targetId))
        .toList(growable: false);
  }

  /// Active hints whose `entryTargetIds` contain [targetId].
  static List<FeatureHint> activeEntryHintsForTarget(String targetId) {
    final activeIds = activeHintIdsNotifier.value;
    if (activeIds.isEmpty) return const [];
    return _allHints()
        .where((h) => activeIds.contains(h.id) && h.targetsEntry(targetId))
        .toList(growable: false);
  }

  /// Active hints whose `destinationTargetIds` contain [targetId].
  static List<FeatureHint> activeDestinationHintsForTarget(String targetId) {
    final activeIds = activeHintIdsNotifier.value;
    if (activeIds.isEmpty) return const [];
    return _allHints()
        .where(
          (h) => activeIds.contains(h.id) && h.targetsDestination(targetId),
        )
        .toList(growable: false);
  }

  /// Returns `true` if any active hint targets [targetId] (entry or
  /// destination).
  static bool hasActiveHintForTarget(String targetId) {
    final activeIds = activeHintIdsNotifier.value;
    if (activeIds.isEmpty) return false;
    return _allHints().any(
      (h) => activeIds.contains(h.id) && h.targets(targetId),
    );
  }

  /// Returns `true` if any active hint has [targetId] as an entry target.
  static bool hasActiveEntryHintForTarget(String targetId) {
    final activeIds = activeHintIdsNotifier.value;
    if (activeIds.isEmpty) return false;
    return _allHints().any(
      (h) => activeIds.contains(h.id) && h.targetsEntry(targetId),
    );
  }

  /// Returns `true` if any active hint has [targetId] as a destination target.
  static bool hasActiveDestinationHintForTarget(String targetId) {
    final activeIds = activeHintIdsNotifier.value;
    if (activeIds.isEmpty) return false;
    return _allHints().any(
      (h) => activeIds.contains(h.id) && h.targetsDestination(targetId),
    );
  }

  /// Marks [hintId] as completed and persists completion in
  /// [SharedPreferences].
  static Future<void> completeHint(String hintId) {
    return completeHints([hintId]);
  }

  /// Marks multiple hint IDs as completed atomically and persists them.
  static Future<void> completeHints(Iterable<String> hintIds) {
    final idsToComplete =
        hintIds.where((id) => id.isNotEmpty).toSet();
    if (idsToComplete.isEmpty) return Future<void>.value();

    _stateEpoch++;
    final currentActive = activeHintIdsNotifier.value;
    if (currentActive.any(idsToComplete.contains)) {
      final updated = Set<String>.from(currentActive)..removeAll(idsToComplete);
      activeHintIdsNotifier.value = Set<String>.unmodifiable(updated);
    }

    final capturedResetEpoch = _resetEpoch;
    final currentVersion = _currentCatalogVersion;

    _prefsWriteQueue = _prefsWriteQueue.then((_) async {
      if (_resetEpoch != capturedResetEpoch) return;
      try {
        final prefs = await SharedPreferences.getInstance();
        if (_resetEpoch != capturedResetEpoch) return;
        if (prefs.getString(prefKeyHintsCatalogVersion) == null) {
          await prefs.setString(prefKeyHintsCatalogVersion, currentVersion);
        }
        final existing =
            (prefs.getStringList(prefKeyCompletedHints) ?? const []).toSet();
        existing.addAll(idsToComplete);
        await prefs.setStringList(
          prefKeyCompletedHints,
          existing.toList(growable: false),
        );
      } catch (_) {}
    });

    return _prefsWriteQueue;
  }

  /// Completes all currently active hints that target [targetId].
  static Future<void> completeHintsForTarget(String targetId) {
    final matchingIds =
        activeHintsForTarget(targetId).map((h) => h.id).toList(growable: false);
    if (matchingIds.isEmpty) return Future<void>.value();
    return completeHints(matchingIds);
  }

  /// Dismisses [hintId] so it is no longer shown until a future catalog drop.
  static Future<void> dismissHint(String hintId) => completeHint(hintId);

  /// Clears persisted hint completions and re-syncs for the current catalog.
  static Future<void> resetHints() async {
    _stateEpoch++;
    _resetEpoch++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(prefKeyCompletedHints);
    } catch (_) {}
    await syncForCurrentCatalog();
  }

  // ---------------------------------------------------------------------------
  // Single-display visual slot registry
  // ---------------------------------------------------------------------------

  /// Claims a single display slot for [targetId] using [token].
  ///
  /// Higher [priority] candidates win over lower-priority ones; ties keep the
  /// earliest mounted candidate so lists show at most one indicator per target.
  /// Returns `true` if [token] currently owns the slot.
  static bool claimVisualSlot(
    String targetId,
    Object token, {
    int priority = 0,
  }) {
    final list = _slotCandidates.putIfAbsent(
      targetId,
      () => <_VisualSlotCandidate>[],
    );
    final existingIndex = list.indexWhere((c) => identical(c.token, token));
    if (existingIndex >= 0) {
      if (list[existingIndex].priority == priority) {
        return identical(_slotWinners[targetId], token);
      }
      list[existingIndex].priority = priority;
    } else {
      list.add(
        _VisualSlotCandidate(
          token: token,
          priority: priority,
          order: _slotOrderCounter++,
        ),
      );
    }

    _recomputeSlotWinner(targetId);
    return identical(_slotWinners[targetId], token);
  }

  /// Releases [token]'s claim on [targetId], allowing the next highest-priority
  /// eligible candidate to win the slot.
  static void releaseVisualSlot(String targetId, Object token) {
    final list = _slotCandidates[targetId];
    if (list == null) return;
    final beforeLen = list.length;
    list.removeWhere((c) => identical(c.token, token));
    if (list.length == beforeLen) return;
    if (list.isEmpty) {
      _slotCandidates.remove(targetId);
    }
    _recomputeSlotWinner(targetId);
  }

  /// Returns whether [token] is the current visual slot owner for [targetId].
  static bool ownsVisualSlot(String targetId, Object token) {
    return identical(_slotWinners[targetId], token);
  }

  /// Returns the current winning slot token for [targetId], or `null`.
  static Object? currentVisualSlotOwner(String targetId) {
    return _slotWinners[targetId];
  }

  /// Reactive listenable notified whenever the visual slot owner for [targetId]
  /// changes.
  static ValueListenable<Object?> visualSlotListenable(String targetId) {
    return _slotNotifiers.putIfAbsent(
      targetId,
      () => ValueNotifier<Object?>(_slotWinners[targetId]),
    );
  }

  static void _recomputeSlotWinner(String targetId) {
    final list = _slotCandidates[targetId];
    Object? winner;
    if (list != null && list.isNotEmpty) {
      _VisualSlotCandidate best = list.first;
      for (int i = 1; i < list.length; i++) {
        final candidate = list[i];
        if (candidate.priority > best.priority ||
            (candidate.priority == best.priority &&
                candidate.order < best.order)) {
          best = candidate;
        }
      }
      winner = best.token;
    }

    final previous = _slotWinners[targetId];
    if (winner == null) {
      _slotWinners.remove(targetId);
    } else {
      _slotWinners[targetId] = winner;
    }

    if (!identical(previous, winner)) {
      _scheduleSlotNotification(targetId);
    }
  }

  static bool get _isInBuildOrFinalizePhase {
    try {
      final phase = SchedulerBinding.instance.schedulerPhase;
      return phase == SchedulerPhase.persistentCallbacks ||
          phase == SchedulerPhase.midFrameMicrotasks;
    } catch (_) {
      return false;
    }
  }

  static void _scheduleSlotNotification(String targetId) {
    _dirtySlotTargets.add(targetId);
    if (!_isInBuildOrFinalizePhase) {
      _flushSlotNotifications();
      return;
    }
    if (_slotFlushScheduled) return;
    _slotFlushScheduled = true;
    try {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _slotFlushScheduled = false;
        _flushSlotNotifications();
      });
    } catch (_) {
      _slotFlushScheduled = false;
      _flushSlotNotifications();
    }
  }

  static void _flushSlotNotifications() {
    if (_dirtySlotTargets.isEmpty) return;
    final targets = List<String>.from(_dirtySlotTargets);
    _dirtySlotTargets.clear();
    for (final targetId in targets) {
      final notifier = _slotNotifiers[targetId];
      if (notifier != null) {
        final winner = _slotWinners[targetId];
        if (!identical(notifier.value, winner)) {
          notifier.value = winner;
        }
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Testing helpers
  // ---------------------------------------------------------------------------

  /// Resets all in-memory hint state, overrides, and visual slots for tests.
  @visibleForTesting
  static void resetStateForTesting() {
    _stateEpoch++;
    _resetEpoch++;
    _inFlightSync = null;
    _inFlightSyncEpoch = -1;
    _prefsWriteQueue = Future<void>.value();
    catalogHintsOverride = null;
    catalogVersionOverride = null;
    activeHintIdsNotifier.value = const {};

    _slotCandidates.clear();
    _slotWinners.clear();
    _dirtySlotTargets.clear();
    _slotFlushScheduled = false;
    _slotOrderCounter = 0;
    for (final notifier in _slotNotifiers.values) {
      notifier.value = null;
    }
  }

  /// Directly activates [hints] in memory for widget/unit testing without
  /// needing [SharedPreferences] catalog setup.
  @visibleForTesting
  static void activateHintsForTesting(List<FeatureHint> hints) {
    _stateEpoch++;
    catalogHintsOverride = List<FeatureHint>.unmodifiable(hints);
    activeHintIdsNotifier.value = Set<String>.unmodifiable(
      hints.map((h) => h.id),
    );
  }
}
