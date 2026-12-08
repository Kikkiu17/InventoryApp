import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/search_result.dart';
import '../models/settings.dart';
import '../services/data_service.dart';
import '../services/pdf_export_service.dart';
import 'component_view_dialog.dart';
import 'image_viewer.dart';
import '../main.dart';

class GlobalSearchDelegate extends SearchDelegate<void> {
  final DataService ds;
  Future<List<GlobalSearchResult>>? _searchFuture;
  String? _lastQuery;
  List<GlobalSearchResult>? _lastResults;

  GlobalSearchDelegate(this.ds);

  @override
  String? get searchFieldLabel =>
      AppLocalizations.current.searchAllInventoriesPlaceholder;

  @override
  List<Widget>? buildActions(BuildContext context) {
    final l10n = context.l10n;
    return [
      if (query.isNotEmpty) ...[
        IconButton(
          icon: const Icon(Icons.picture_as_pdf),
          tooltip: l10n.exportPdfTooltip,
          onPressed: () async {
            final results = _lastResults ??
                await (_searchFuture ?? ds.globalSearch(query));
            if (!context.mounted) return;
            if (results.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(l10n.noComponentsFound)),
              );
              return;
            }
            await PdfExportService.exportGlobalSearchResults(
              context: context,
              items: results,
              settings: ds.settings,
              query: query,
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.clear),
          onPressed: () {
            query = '';
            showSuggestions(context);
          },
        ),
      ],
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    final l10n = context.l10n;
    if (query.trim().isEmpty) return const SizedBox();

    if (_lastQuery != query) {
      _lastQuery = query;
      _searchFuture = ds.globalSearch(query);
    }

    return FutureBuilder<List<GlobalSearchResult>>(
      future: _searchFuture,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          _lastResults = snapshot.data;
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('${l10n.error}: ${snapshot.error}'));
        }

        final allResults = snapshot.data ?? [];
        final inventoryResults = allResults.where((r) => r.inventoryId != '_buffer_').toList();
        final bufferResults = allResults.where((r) => r.inventoryId == '_buffer_').toList();

        if (inventoryResults.isEmpty && bufferResults.isEmpty) {
          return Center(child: Text(l10n.noComponentsFound));
        }

        final theme = Theme.of(context);
        final cs = theme.colorScheme;

        return ListView(
          children: [
            if (inventoryResults.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  l10n.inventoryComponentsSectionHeader,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    letterSpacing: 1.2,
                    color: cs.primary,
                  ),
                ),
              ),
              ...inventoryResults.map((res) => GlobalSearchResultTile(
                    res: res,
                    query: query,
                    ds: ds,
                    onBeforeNavigate: () => close(context, null),
                  )),
            ],
            if (inventoryResults.isNotEmpty && bufferResults.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Divider(height: 1, thickness: 1),
              ),
            ],
            if (bufferResults.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  l10n.bufferComponentsSectionHeader,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    letterSpacing: 1.2,
                    color: cs.secondary,
                  ),
                ),
              ),
              ...bufferResults.map((res) => GlobalSearchResultTile(
                    res: res,
                    query: query,
                    ds: ds,
                    onBeforeNavigate: () => close(context, null),
                  )),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    if (query.trim().isEmpty) {
      return Center(
        child: Text(context.l10n.searchInAllInventories),
      );
    }
    return buildResults(context);
  }
}

class GlobalSearchResultTile extends StatelessWidget {
  final GlobalSearchResult res;
  final String query;
  final DataService? ds;
  final VoidCallback? onBeforeNavigate;

  const GlobalSearchResultTile({
    super.key,
    required this.res,
    required this.query,
    this.ds,
    this.onBeforeNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveDs = ds ?? context.read<DataService>();
    return ListenableBuilder(
      listenable: effectiveDs,
      builder: (context, _) => _buildTile(context, effectiveDs),
    );
  }

  Widget _buildTile(BuildContext context, DataService effectiveDs) {
    final l10n = context.l10n;
    final isBuffer = res.inventoryId == '_buffer_';
    final effectiveInventoryId = isBuffer ? '_buffer_' : res.inventoryId;
    final persistTarget = resolveCropPersistTarget(
      effectiveDs,
      res.component.id,
      inventoryId: effectiveInventoryId,
    );
    final c = persistTarget == CropPersistTarget.activeInventory
        ? effectiveDs.components.firstWhere(
            (comp) => comp.id == res.component.id,
            orElse: () => res.component,
          )
        : (persistTarget == CropPersistTarget.buffer
            ? effectiveDs.bufferComponents.firstWhere(
                (comp) => comp.id == res.component.id,
                orElse: () => res.component,
              )
            : res.component);
    final cs = Theme.of(context).colorScheme;

    // Resolve property definitions for this component's inventory
    final availableSpecialTags = res.specialTags ??
        effectiveDs.getSpecialTagsForInventory(res.inventoryId) ??
        effectiveDs.settings.specialTags;

    // Filter properties with non-empty value and configured short identifier
    final shortProperties = <MapEntry<SpecialTag, String>>[];
    for (final entry in c.specialTagValues.entries) {
      final val = entry.value.trim();
      if (val.isEmpty) continue;
      final st =
          availableSpecialTags.where((s) => s.name == entry.key).firstOrNull;
      if (st != null && st.shortId.trim().isNotEmpty) {
        shortProperties.add(MapEntry(st, val));
      }
    }

    final hasCabinets = c.cabinet > 1;
    final isUnassigned = c.drawer.isEmpty;
    final hasZone = c.drawerZone != null;

    final drawerText = isBuffer
        ? 'Buffer'
        : (isUnassigned
            ? l10n.unassignedDrawerShort
            : (hasCabinets
                ? '${c.cabinet}-${c.drawer}${hasZone ? '\nZ${c.drawerZone}' : ''}'
                : '${c.drawer}${hasZone ? '\nZ${c.drawerZone}' : ''}'));

    final Widget leadingBadge = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () async {
          if (isBuffer) {
            onBeforeNavigate?.call();
            globalMainShellKey.currentState?.switchTab(1);
            final mainContext = globalMainShellKey.currentContext;
            if (mainContext != null && mainContext.mounted) {
              ScaffoldMessenger.of(mainContext).showSnackBar(SnackBar(
                content: Text(l10n.passedToBuffer),
                behavior: SnackBarBehavior.floating,
              ));
            }
            return;
          }
          if (isUnassigned) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l10n.unassignedPosition),
                behavior: SnackBarBehavior.floating,
              ),
            );
            return;
          }
          try {
            final mainContext = globalMainShellKey.currentContext;
            onBeforeNavigate?.call();
            if (res.inventoryId != effectiveDs.currentInventoryId) {
              await effectiveDs.switchInventory(res.inventoryId);
              if (mainContext != null && mainContext.mounted) {
                ScaffoldMessenger.of(mainContext).showSnackBar(SnackBar(
                  content: Text(l10n.switchedToInventory(res.inventoryName)),
                  behavior: SnackBarBehavior.floating,
                ));
              }
            }
            effectiveDs.highlightComponentOnMap(c);
            globalMainShellKey.currentState?.switchTab(0);
          } catch (e) {
            final mainContext = globalMainShellKey.currentContext ?? context;
            if (mainContext.mounted) {
              ScaffoldMessenger.of(mainContext).showSnackBar(
                SnackBar(content: Text('${l10n.error}: $e')),
              );
            }
          }
        },
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: isBuffer
                ? cs.secondaryContainer
                : (isUnassigned ? cs.errorContainer : cs.secondaryContainer),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isBuffer
                    ? Icons.shopping_bag_outlined
                    : (isUnassigned
                        ? Icons.location_off_outlined
                        : (hasCabinets
                            ? Icons.kitchen_outlined
                            : Icons.inbox_outlined)),
                size: 16,
                color: isBuffer
                    ? cs.onSecondaryContainer
                    : (isUnassigned ? cs.onErrorContainer : cs.onSecondaryContainer),
              ),
              const SizedBox(height: 1),
              Text(
                drawerText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: (isBuffer || !isUnassigned) ? 11 : 10,
                  height: 1.05,
                  fontWeight: FontWeight.bold,
                  color: isBuffer
                      ? cs.onSecondaryContainer
                      : (isUnassigned ? cs.onErrorContainer : cs.onSecondaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return ListTile(
      leading: leadingBadge,
      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            c.description.isNotEmpty ? c.description : l10n.noDescription,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (c.tags.isNotEmpty || shortProperties.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                ...c.tags.map((t) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    t,
                    style: TextStyle(
                      fontSize: 9,
                      color: cs.onSecondaryContainer,
                    ),
                  ),
                )),
                ...shortProperties.map((entry) {
                  final st = entry.key;
                  final val = entry.value;
                  final formattedVal = formatValueWithUnit(val, st.unit);
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: cs.tertiaryContainer,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${st.shortId}: $formattedVal',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: cs.onTertiaryContainer,
                      ),
                    ),
                  );
                }),
              ],
            ),
          ],
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (c.images.isNotEmpty) ...[
            GestureDetector(
              key: ValueKey('global_search_image_${c.id}'),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (viewerCtx) => FullscreenImageViewer(
                      images: List<String>.from(c.images),
                      initialIndex: 0,
                      inventoryId: effectiveInventoryId,
                      onCropImage: persistTarget != CropPersistTarget.none
                          ? (imgIndex, imgPath) => cropAndPersistComponentImage(
                                viewerCtx,
                                dataService: effectiveDs,
                                component: c,
                                imageIndex: imgIndex,
                                imagePath: imgPath,
                                inventoryId: effectiveInventoryId,
                              )
                          : null,
                    ),
                  ),
                );
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: _buildImageWidget(
                    effectiveDs,
                    c.images.first,
                    effectiveInventoryId,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color:
                        isBuffer ? cs.secondaryContainer : cs.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    res.inventoryName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: isBuffer
                          ? cs.onSecondaryContainer
                          : cs.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: c.quantity == 0
                      ? cs.errorContainer.withValues(alpha: 0.6)
                      : cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  l10n.qtyShort(c.quantity),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: c.quantity == 0 ? cs.error : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      onTap: () {
        showDialog(
          context: context,
          builder: (ctx) => ComponentViewDialog(
            component: c,
            inventoryId: effectiveInventoryId,
            settings: res.settings ??
                AppSettings(
                  containers: effectiveDs.settings.containers,
                  availableTags: effectiveDs.settings.availableTags,
                  tagTree: effectiveDs.settings.tagTree,
                  specialTags: availableSpecialTags,
                  drawerDividers: effectiveDs.settings.drawerDividers,
                  bufferBags: effectiveDs.settings.bufferBags,
                ),
            onEdit: () {
              ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                content: Text(l10n.editComponentDirectlyFromList),
              ));
            },
            onGoToPosition: () async {
              try {
                final mainContext = globalMainShellKey.currentContext;
                onBeforeNavigate?.call();

                if (isBuffer) {
                  globalMainShellKey.currentState?.switchTab(1);
                  if (mainContext != null && mainContext.mounted) {
                    ScaffoldMessenger.of(mainContext).showSnackBar(SnackBar(
                      content: Text(l10n.passedToBuffer),
                      behavior: SnackBarBehavior.floating,
                    ));
                  }
                } else {
                  await effectiveDs.switchInventory(res.inventoryId);
                  effectiveDs.setGlobalSearchQuery(c.name);
                  if (c.drawer.isNotEmpty) {
                    effectiveDs.highlightComponentOnMap(c);
                  }
                  globalMainShellKey.currentState?.switchTab(0);
                  if (mainContext != null && mainContext.mounted) {
                    ScaffoldMessenger.of(mainContext).showSnackBar(SnackBar(
                      content: Text(l10n.switchedToInventory(res.inventoryName)),
                      behavior: SnackBarBehavior.floating,
                    ));
                  }
                }
              } catch (e) {
                final mainContext = globalMainShellKey.currentContext ?? context;
                if (mainContext.mounted) {
                  ScaffoldMessenger.of(mainContext).showSnackBar(
                    SnackBar(content: Text('${l10n.error}: $e')),
                  );
                }
              }
            },
          ),
        );
      },
    );
  }

  Widget _buildImageWidget(
    DataService ds,
    String imagePath,
    String inventoryId,
  ) {
    if (imagePath.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(imagePath)) {
      return Image.file(
        File(imagePath),
        fit: BoxFit.cover,
        errorBuilder: (ctx, err, st) => const Icon(Icons.broken_image),
      );
    } else if (imagePath.startsWith('http://') ||
        imagePath.startsWith('https://')) {
      return Image.network(
        imagePath,
        fit: BoxFit.cover,
        errorBuilder: (ctx, err, st) => const Icon(Icons.broken_image),
      );
    } else {
      final localPath = ds.getLocalAttachmentPathSync(imagePath, inventoryId);
      if (localPath.isNotEmpty) {
        final localFile = File(localPath);
        if (localFile.existsSync()) {
          return Image.file(
            localFile,
            fit: BoxFit.cover,
            errorBuilder: (ctx, err, st) => const Icon(Icons.broken_image),
          );
        }
      }
      if (ds.mode == StorageMode.remote && ds.serverConnected) {
        final url = ds.getAttachmentUrl(imagePath, inventoryId);
        if (url.isNotEmpty) {
          return Image.network(
            url,
            fit: BoxFit.cover,
            errorBuilder: (ctx, err, st) => const Icon(Icons.broken_image),
          );
        }
      }
      return Image.file(
        File(localPath),
        fit: BoxFit.cover,
        errorBuilder: (ctx, err, st) => const Icon(Icons.broken_image),
      );
    }
  }
}
