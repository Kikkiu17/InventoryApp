import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:open_filex/open_filex.dart';
import '../l10n/app_localizations.dart';
import '../models/component.dart';
import '../models/settings.dart';
import '../services/data_service.dart';
import 'image_crop_screen.dart';
import 'image_viewer.dart';

/// Identifies where a component lives so in-place image cropping only persists
/// to the active inventory or the shared buffer (never cross-inventory).
enum CropPersistTarget { activeInventory, buffer, none }

bool _isAbsolutePath(String path) {
  return path.startsWith('/') || RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(path);
}

/// Determines whether [componentId] can safely persist an in-place cropped
/// image via [DataService.uploadAttachment] + `updateComponent` /
/// `updateBufferComponent`.
///
/// Cross-inventory items (`inventoryId` set to another inventory) always return
/// [CropPersistTarget.none] so attachments are never uploaded into the wrong
/// inventory.
CropPersistTarget resolveCropPersistTarget(
  DataService ds,
  String componentId, {
  String? inventoryId,
}) {
  final hasExplicitInv = inventoryId != null && inventoryId.isNotEmpty;
  if (inventoryId == '_buffer_') {
    return ds.bufferComponents.any((c) => c.id == componentId)
        ? CropPersistTarget.buffer
        : CropPersistTarget.none;
  }
  if (hasExplicitInv && inventoryId != ds.currentInventoryId) {
    return CropPersistTarget.none;
  }
  if (ds.components.any((c) => c.id == componentId)) {
    return CropPersistTarget.activeInventory;
  }
  if (!hasExplicitInv && ds.bufferComponents.any((c) => c.id == componentId)) {
    return CropPersistTarget.buffer;
  }
  return CropPersistTarget.none;
}

/// Generates a clean image filename matching [ComponentDialog]'s upload
/// convention (`<shortBase>_<index+1><ext>`).
String buildCroppedImageFilename({
  required String componentName,
  required int imageIndex,
  required String croppedPath,
}) {
  final extMatch = RegExp(r'\.[a-zA-Z0-9]+$').firstMatch(croppedPath);
  final ext = extMatch != null ? extMatch.group(0)!.toLowerCase() : '.jpg';

  final cleanComp = componentName
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  final shortBase = cleanComp.isNotEmpty
      ? (cleanComp.length > 20
          ? cleanComp.substring(0, 20).replaceAll(RegExp(r'_+$'), '')
          : cleanComp)
      : 'foto';

  return '${shortBase}_${imageIndex + 1}$ext';
}

Future<void> _tryDeleteTempFile(String path) async {
  try {
    final f = File(path);
    if (await f.exists()) {
      await f.delete();
    }
  } catch (_) {}
}

/// Opens [cropExistingImage] for a component's pre-existing image and, if the
/// user confirms an actual crop, uploads the cropped JPEG via [DataService] and
/// persists the updated component (active inventory or buffer).
///
/// Returns the newly saved image reference (for [FullscreenImageViewer] to
/// display immediately), or `null` if canceled, unmodified, not persistable, or
/// failed.
Future<String?> cropAndPersistComponentImage(
  BuildContext context, {
  required DataService dataService,
  required Component component,
  required int imageIndex,
  required String imagePath,
  String? inventoryId,
}) async {
  final target = resolveCropPersistTarget(
    dataService,
    component.id,
    inventoryId: inventoryId,
  );
  if (target == CropPersistTarget.none) return null;

  final effectiveInventoryId =
      target == CropPersistTarget.buffer ? '_buffer_' : inventoryId;

  final croppedPath = await cropExistingImage(
    context,
    imagePath: imagePath,
    dataService: dataService,
    inventoryId: effectiveInventoryId,
  );
  if (croppedPath == null) return null;

  // Re-verify target after async crop in case active inventory changed mid-crop,
  // and always re-read the latest component state so cropping multiple images
  // within one FullscreenImageViewer session never clobbers earlier edits.
  final currentTarget = resolveCropPersistTarget(
    dataService,
    component.id,
    inventoryId: inventoryId,
  );
  if (currentTarget != target) {
    await _tryDeleteTempFile(croppedPath);
    return null;
  }

  final latestComp = target == CropPersistTarget.buffer
      ? dataService.bufferComponents
          .where((c) => c.id == component.id)
          .firstOrNull
      : dataService.components
          .where((c) => c.id == component.id)
          .firstOrNull;
  if (latestComp == null) {
    await _tryDeleteTempFile(croppedPath);
    return null;
  }

  int targetIndex = imageIndex;
  if (targetIndex < 0 ||
      targetIndex >= latestComp.images.length ||
      latestComp.images[targetIndex] != imagePath) {
    targetIndex = latestComp.images.indexOf(imagePath);
  }
  if (targetIndex < 0 || targetIndex >= latestComp.images.length) {
    await _tryDeleteTempFile(croppedPath);
    return null;
  }

  final filename = buildCroppedImageFilename(
    componentName: latestComp.name,
    imageIndex: targetIndex,
    croppedPath: croppedPath,
  );

  final uploadedName = await dataService.uploadAttachment(croppedPath, filename);
  if (uploadedName == null || uploadedName.isEmpty) {
    await _tryDeleteTempFile(croppedPath);
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.l10n.cropPhotoError)),
      );
    }
    return null;
  }

  final updatedImages = List<String>.from(latestComp.images);
  updatedImages[targetIndex] = uploadedName;
  final updatedComp = latestComp.copyWith(images: updatedImages);

  try {
    if (target == CropPersistTarget.buffer) {
      await dataService.updateBufferComponent(updatedComp);
    } else {
      await dataService.updateComponent(updatedComp);
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('${context.l10n.error}: $e')),
      );
    }
    return null;
  } finally {
    if (uploadedName != croppedPath) {
      await _tryDeleteTempFile(croppedPath);
    }
  }

  return uploadedName;
}

class ComponentViewDialog extends StatelessWidget {
  final Component component;
  final AppSettings settings;
  final String? inventoryId;
  final VoidCallback? onEdit;
  final VoidCallback? onGoToPosition;

  const ComponentViewDialog({
    super.key,
    required this.component,
    required this.settings,
    this.inventoryId,
    this.onEdit,
    this.onGoToPosition,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final ds = Provider.of<DataService>(context);

    // Get the latest component from the state in case it was updated (e.g. quantity or cropped image changed)
    final persistTarget = resolveCropPersistTarget(
      ds,
      component.id,
      inventoryId: inventoryId,
    );
    final Component currentComp;
    if (persistTarget == CropPersistTarget.activeInventory) {
      currentComp = ds.components
          .firstWhere((c) => c.id == component.id, orElse: () => component);
    } else if (persistTarget == CropPersistTarget.buffer) {
      currentComp = ds.bufferComponents
          .firstWhere((c) => c.id == component.id, orElse: () => component);
    } else {
      currentComp = component;
    }
    final effectiveViewerInventoryId =
        persistTarget == CropPersistTarget.buffer ? '_buffer_' : inventoryId;
    final persistInventoryId = persistTarget == CropPersistTarget.buffer
        ? '_buffer_'
        : (inventoryId ?? ds.currentInventoryId);

    return AlertDialog(
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(currentComp.name)),
          if (ds.isRemote && ds.inventories.length > 1 && inventoryId != '_buffer_')
            IconButton(
              icon: const Icon(Icons.drive_file_move_outlined),
              tooltip: l10n.moveToAnotherInventory,
              color: cs.secondary,
              onPressed: () => _showMoveDialog(context, ds, currentComp),
            ),
          if (onEdit != null)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: l10n.editAction,
              color: cs.primary,
              onPressed: () {
                Navigator.pop(context); // close view
                onEdit!();
              },
            ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (currentComp.description.isNotEmpty) ...[
              Text(currentComp.description, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 16),
            ],
            // Posizione
            () {
              if (currentComp.drawer.isEmpty) {
                return _InfoRow(
                  icon: Icons.location_on_outlined, 
                  label: l10n.positionTitle, 
                  value: l10n.notAssigned,
                );
              }
              final container = settings.containers.firstWhere(
                (c) => c.id == currentComp.cabinet,
                orElse: () => ContainerConfig(id: currentComp.cabinet, name: l10n.containerNumber(currentComp.cabinet), rows: 4, columns: 6),
              );
              final containerDisplayName = container.name.isNotEmpty ? container.name : l10n.containerNumber(container.id);
              
              final basePos = settings.numCabinets > 1 
                  ? '$containerDisplayName, ${l10n.drawerNumber(currentComp.drawer)}' 
                  : l10n.drawerNumber(currentComp.drawer);
              
              if (currentComp.drawerZone != null) {
                final key = '${currentComp.cabinet}_${currentComp.drawer}';
                final zones = settings.drawerDividers[key] ?? 1;
                final zoneText = getZoneLabel(currentComp.drawerZone!, zones, l10n);
                return _InfoRow(
                  icon: Icons.location_on_outlined, 
                  label: l10n.positionTitle, 
                  value: '$basePos (${l10n.compZoneLabel}: $zoneText)',
                );
              }
              return _InfoRow(
                icon: Icons.location_on_outlined, 
                label: l10n.positionTitle, 
                value: basePos,
              );
            }(),
            const SizedBox(height: 16),
            // Quantità con bottoni
            Row(
              children: [
                Icon(Icons.inventory_2_outlined, color: cs.primary, size: 20),
                const SizedBox(width: 8),
                Text(l10n.quantityLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                IconButton(icon: const Icon(Icons.remove), onPressed: () => ds.updateQuantity(currentComp.id, -1, inventoryId)),
                SizedBox(
                  width: 40,
                  child: Text('${currentComp.quantity}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                IconButton(icon: const Icon(Icons.add), onPressed: () => ds.updateQuantity(currentComp.id, 1, inventoryId)),
              ],
            ),
            const SizedBox(height: 16),
            // Tags
            if (currentComp.tags.isNotEmpty) ...[
              Text(l10n.tagsLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6, runSpacing: 6,
                children: currentComp.tags.map((t) => Chip(
                  label: Text(t, style: TextStyle(color: cs.onPrimaryContainer, fontSize: 12)), 
                  backgroundColor: cs.primaryContainer,
                  padding: EdgeInsets.zero,
                )).toList(),
              ),
              const SizedBox(height: 16),
            ],
            // Proprietà (Special Tags)
            if (currentComp.specialTagValues.isNotEmpty) ...[
              Text(l10n.propertiesLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              ...currentComp.specialTagValues.entries.map((e) {
                final st = settings.specialTags.where((s) => s.name == e.key).firstOrNull;
                final unit = st?.unit ?? '';
                final formatted = _formatValueWithUnit(e.value, unit);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Text('${e.key}: ', style: TextStyle(color: cs.onSurfaceVariant)),
                      Text(formatted, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 16),
            ],
            // Immagini
            if (currentComp.images.isNotEmpty) ...[
              Text(l10n.imagesSectionTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              SizedBox(
                height: 100,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: currentComp.images.asMap().entries.map((entry) {
                      final index = entry.key;
                      final path = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: GestureDetector(
                          key: ValueKey('component_view_image_$index'),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (viewerCtx) => FullscreenImageViewer(
                                  images: List<String>.from(currentComp.images),
                                  initialIndex: index,
                                  inventoryId: effectiveViewerInventoryId,
                                  onCropImage:
                                      persistTarget != CropPersistTarget.none
                                          ? (imgIndex, imgPath) =>
                                              cropAndPersistComponentImage(
                                                viewerCtx,
                                                dataService: ds,
                                                component: currentComp,
                                                imageIndex: imgIndex,
                                                imagePath: imgPath,
                                                inventoryId: persistInventoryId,
                                              )
                                          : null,
                                ),
                              ),
                            );
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 100,
                              height: 100,
                              child: _buildImageWidget(
                                context,
                                path,
                                effectiveViewerInventoryId,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            // Allegati
            if (currentComp.attachments.isNotEmpty) ...[
              Text(l10n.attachmentsTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Column(
                children: currentComp.attachments.map((a) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(a.isLink ? Icons.link : Icons.insert_drive_file, color: cs.primary),
                  title: Text(a.name, style: TextStyle(color: cs.primary, decoration: TextDecoration.underline)),
                  onTap: () => _openAttachment(context, a, ds),
                )).toList(),
              ),
            ]
          ],
        ),
      ),
      actions: [
        if (onGoToPosition != null)
          FilledButton.tonalIcon(
            icon: const Icon(Icons.explore_outlined, size: 18),
            label: Text(l10n.goToPosition),
            onPressed: () {
              Navigator.pop(context);
              onGoToPosition!();
            },
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.close)),
      ],
    );
  }

  String _formatValueWithUnit(String value, String unit) {
    if (unit.isEmpty) return value;
    final v = value.trim();
    final regEnd = RegExp(r'^([0-9]+(?:\.[0-9]+)?)([a-zA-Zµ])$');
    final match = regEnd.firstMatch(v);
    if (match != null) {
      return '${match.group(1)}${match.group(2)}$unit'; 
    }
    return '$v$unit';
  }

  Future<void> _openAttachment(BuildContext context, Attachment a, DataService ds) async {
    if (a.isLink) {
      final uri = Uri.parse(a.path);
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    } else {
      try {
        final localPath = await ds.getOrDownloadAttachment(a.path, inventoryId);
        await OpenFilex.open(localPath);
      } catch (_) {}
    }
  }

  Widget _buildImageWidget(
    BuildContext context,
    String imagePath, [
    String? effectiveInvId,
  ]) {
    final ds = Provider.of<DataService>(context, listen: false);
    final invId = effectiveInvId ?? inventoryId;
    if (_isAbsolutePath(imagePath)) {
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
      final localPath = ds.getLocalAttachmentPathSync(imagePath, invId);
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
        return Image.network(
          ds.getAttachmentUrl(imagePath, invId),
          fit: BoxFit.cover,
          errorBuilder: (ctx, err, st) => const Icon(Icons.broken_image),
        );
      } else {
        return Image.file(
          File(localPath),
          fit: BoxFit.cover,
          errorBuilder: (ctx, err, st) => const Icon(Icons.broken_image),
        );
      }
    }
  }

  Future<void> _showMoveDialog(BuildContext context, DataService ds, Component component) async {
    final l10n = context.l10n;
    final sourceInvId = (inventoryId != null && inventoryId!.isNotEmpty) ? inventoryId! : ds.currentInventoryId;
    final otherInventories = ds.inventories.where((inv) => inv.id != sourceInvId).toList();
    if (otherInventories.isEmpty) return;

    InventoryMeta? selectedInventory = otherInventories.first;

    final targetInv = await showDialog<InventoryMeta>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text(l10n.moveComponentTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.selectDestinationInventoryFor(component.name)),
                const SizedBox(height: 16),
                DropdownButtonFormField<InventoryMeta>(
                  initialValue: selectedInventory,
                  decoration: InputDecoration(
                    labelText: l10n.targetInventoryLabel,
                    border: const OutlineInputBorder(),
                  ),
                  items: otherInventories.map((inv) => DropdownMenuItem<InventoryMeta>(
                    value: inv,
                    child: Text(inv.name),
                  )).toList(),
                  onChanged: (val) {
                    setState(() {
                      selectedInventory = val;
                    });
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: selectedInventory != null ? () => Navigator.pop(ctx, selectedInventory) : null,
                child: Text(l10n.moveAction),
              ),
            ],
          );
        }
      ),
    );

    if (targetInv == null) return;

    try {
      // Close the view dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      await ds.moveComponent(component.id, targetInv.id, sourceInvId);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(l10n.componentMovedTo(targetInv.name)),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Theme.of(context).colorScheme.primary,
        ));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(l10n.errorDuringMove(e.toString())),
          backgroundColor: Theme.of(context).colorScheme.error,
        ));
      }
    }
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _InfoRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary, size: 20),
        const SizedBox(width: 8),
        Text('$label: ', style: const TextStyle(fontWeight: FontWeight.bold)),
        Expanded(child: Text(value)),
      ],
    );
  }
}
