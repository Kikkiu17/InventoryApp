import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../services/data_service.dart';

enum ImageCropAction { confirm, retry, cancel }

class ImageCropResult {
  final ImageCropAction action;
  final String? imagePath;
  final bool wasCropped;

  const ImageCropResult.confirm(
    String this.imagePath, {
    this.wasCropped = true,
  }) : action = ImageCropAction.confirm;

  const ImageCropResult.retry()
      : action = ImageCropAction.retry,
        imagePath = null,
        wasCropped = false;

  const ImageCropResult.cancel()
      : action = ImageCropAction.cancel,
        imagePath = null,
        wasCropped = false;
}

enum CropHandle {
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
  topEdge,
  bottomEdge,
  leftEdge,
  rightEdge,
  move,
}

const Rect fullNormalizedCropRect = Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);

/// Returns true if [normRect] has been meaningfully cropped from the full image.
bool isCropRectModified(Rect normRect) {
  return normRect.left > 0.005 ||
      normRect.top > 0.005 ||
      normRect.right < 0.995 ||
      normRect.bottom < 0.995;
}

/// Computes the rendered image rectangle inside [canvasSize] using [BoxFit.contain]
/// while keeping [padding] around the image so corner handles are easy to grab.
Rect computeImageDisplayRect(
  Size canvasSize,
  Size imageSize, {
  double padding = 24.0,
}) {
  final availableW = (canvasSize.width - padding * 2).clamp(1.0, double.infinity);
  final availableH = (canvasSize.height - padding * 2).clamp(1.0, double.infinity);
  final fitted = applyBoxFit(
    BoxFit.contain,
    imageSize,
    Size(availableW, availableH),
  );
  final dest = fitted.destination;
  final left = (canvasSize.width - dest.width) / 2.0;
  final top = (canvasSize.height - dest.height) / 2.0;
  return Rect.fromLTWH(left, top, dest.width, dest.height);
}

/// Maps a normalized `[0..1]` crop rectangle into screen coordinates inside [imageDisplayRect].
Rect normalizedCropToScreenRect(Rect normRect, Rect imageDisplayRect) {
  return Rect.fromLTRB(
    imageDisplayRect.left + normRect.left * imageDisplayRect.width,
    imageDisplayRect.top + normRect.top * imageDisplayRect.height,
    imageDisplayRect.left + normRect.right * imageDisplayRect.width,
    imageDisplayRect.top + normRect.bottom * imageDisplayRect.height,
  );
}

/// Determines which corner, edge, or interior area of [cropScreenRect] was touched.
/// Corners take highest priority, followed by edges, followed by dragging the box.
CropHandle? hitTestCropHandle(
  Offset localPos,
  Rect cropScreenRect, {
  double cornerRadius = 44.0,
  double edgeRadius = 24.0,
}) {
  final corners = <CropHandle, Offset>{
    CropHandle.topLeft: cropScreenRect.topLeft,
    CropHandle.topRight: cropScreenRect.topRight,
    CropHandle.bottomLeft: cropScreenRect.bottomLeft,
    CropHandle.bottomRight: cropScreenRect.bottomRight,
  };

  CropHandle? bestCorner;
  double bestCornerDist = cornerRadius;
  for (final entry in corners.entries) {
    final dist = (localPos - entry.value).distance;
    if (dist <= bestCornerDist) {
      bestCornerDist = dist;
      bestCorner = entry.key;
    }
  }
  if (bestCorner != null) {
    return bestCorner;
  }

  final withinX = localPos.dx >= cropScreenRect.left - edgeRadius &&
      localPos.dx <= cropScreenRect.right + edgeRadius;
  final withinY = localPos.dy >= cropScreenRect.top - edgeRadius &&
      localPos.dy <= cropScreenRect.bottom + edgeRadius;

  CropHandle? bestEdge;
  double bestEdgeDist = edgeRadius;
  if (withinX) {
    final topDist = (localPos.dy - cropScreenRect.top).abs();
    if (topDist <= bestEdgeDist) {
      bestEdgeDist = topDist;
      bestEdge = CropHandle.topEdge;
    }
    final bottomDist = (localPos.dy - cropScreenRect.bottom).abs();
    if (bottomDist <= bestEdgeDist) {
      bestEdgeDist = bottomDist;
      bestEdge = CropHandle.bottomEdge;
    }
  }
  if (withinY) {
    final leftDist = (localPos.dx - cropScreenRect.left).abs();
    if (leftDist <= bestEdgeDist) {
      bestEdgeDist = leftDist;
      bestEdge = CropHandle.leftEdge;
    }
    final rightDist = (localPos.dx - cropScreenRect.right).abs();
    if (rightDist <= bestEdgeDist) {
      bestEdgeDist = rightDist;
      bestEdge = CropHandle.rightEdge;
    }
  }
  if (bestEdge != null) {
    return bestEdge;
  }

  if (cropScreenRect.contains(localPos)) {
    return CropHandle.move;
  }

  return null;
}

/// Applies a screen-space drag [deltaPx] to [currentNormRect] for the active [handle],
/// clamping strictly inside `[0.0, 1.0]` and preserving a minimum crop dimension.
Rect applyCropDrag(
  Rect currentNormRect,
  CropHandle handle,
  Offset deltaPx,
  Size imageDisplaySize, {
  double minPx = 48.0,
}) {
  if (imageDisplaySize.width <= 0 || imageDisplaySize.height <= 0) {
    return currentNormRect;
  }

  final dx = deltaPx.dx / imageDisplaySize.width;
  final dy = deltaPx.dy / imageDisplaySize.height;
  final minW = (minPx / imageDisplaySize.width).clamp(0.05, 0.5);
  final minH = (minPx / imageDisplaySize.height).clamp(0.05, 0.5);

  double left = currentNormRect.left;
  double top = currentNormRect.top;
  double right = currentNormRect.right;
  double bottom = currentNormRect.bottom;

  switch (handle) {
    case CropHandle.topLeft:
      left = (left + dx).clamp(0.0, right - minW);
      top = (top + dy).clamp(0.0, bottom - minH);
      break;
    case CropHandle.topRight:
      right = (right + dx).clamp(left + minW, 1.0);
      top = (top + dy).clamp(0.0, bottom - minH);
      break;
    case CropHandle.bottomLeft:
      left = (left + dx).clamp(0.0, right - minW);
      bottom = (bottom + dy).clamp(top + minH, 1.0);
      break;
    case CropHandle.bottomRight:
      right = (right + dx).clamp(left + minW, 1.0);
      bottom = (bottom + dy).clamp(top + minH, 1.0);
      break;
    case CropHandle.topEdge:
      top = (top + dy).clamp(0.0, bottom - minH);
      break;
    case CropHandle.bottomEdge:
      bottom = (bottom + dy).clamp(top + minH, 1.0);
      break;
    case CropHandle.leftEdge:
      left = (left + dx).clamp(0.0, right - minW);
      break;
    case CropHandle.rightEdge:
      right = (right + dx).clamp(left + minW, 1.0);
      break;
    case CropHandle.move:
      final w = right - left;
      final h = bottom - top;
      left = (left + dx).clamp(0.0, 1.0 - w);
      top = (top + dy).clamp(0.0, 1.0 - h);
      right = left + w;
      bottom = top + h;
      break;
  }

  return Rect.fromLTRB(left, top, right, bottom);
}

/// Converts a normalized crop rectangle into valid integer pixel bounds for an image.
Rect computeCropPixelRect(Rect normRect, int imageWidth, int imageHeight) {
  final left = (normRect.left * imageWidth).round().clamp(0, imageWidth - 1);
  final top = (normRect.top * imageHeight).round().clamp(0, imageHeight - 1);
  final right = (normRect.right * imageWidth).round().clamp(left + 1, imageWidth);
  final bottom =
      (normRect.bottom * imageHeight).round().clamp(top + 1, imageHeight);
  return Rect.fromLTRB(
    left.toDouble(),
    top.toDouble(),
    right.toDouble(),
    bottom.toDouble(),
  );
}

class _JpegEncodeParams {
  final Uint8List rgbaBytes;
  final int width;
  final int height;

  const _JpegEncodeParams({
    required this.rgbaBytes,
    required this.width,
    required this.height,
  });
}

Uint8List _encodeRgbaToJpeg(_JpegEncodeParams params) {
  final imageObj = img.Image.fromBytes(
    width: params.width,
    height: params.height,
    bytes: params.rgbaBytes.buffer,
    bytesOffset: params.rgbaBytes.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return Uint8List.fromList(img.encodeJpg(imageObj, quality: 85));
}

int _cropOutputCounter = 0;

bool _isAbsoluteFilePath(String path) {
  return path.startsWith('/') || RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(path);
}

Future<Directory> _resolveTempDirectory() async {
  try {
    final dir = await getTemporaryDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  } catch (_) {
    return Directory.systemTemp;
  }
}

String _extractImageExtension(String pathOrUrl) {
  final uri = Uri.tryParse(pathOrUrl);
  final path = uri?.path ?? pathOrUrl;
  final match = RegExp(
    r'\.(jpe?g|png|webp|gif|bmp)$',
    caseSensitive: false,
  ).firstMatch(path);
  return match != null ? match.group(0)!.toLowerCase() : '.jpg';
}

class _ResolvedImageFile {
  final File file;
  final bool isTempDownload;

  const _ResolvedImageFile(this.file, {this.isTempDownload = false});
}

Future<_ResolvedImageFile?> _downloadUrlToTempFile(
  String url, {
  http.Client? httpClient,
  Directory? tempDirectory,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return null;

  final client = httpClient ?? http.Client();
  try {
    final response =
        await client.get(uri).timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        response.bodyBytes.isEmpty) {
      return null;
    }
    final dir = tempDirectory ?? await _resolveTempDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final ext = _extractImageExtension(url);
    final outFile = File(
      '${dir.path}${Platform.pathSeparator}crop_src_${DateTime.now().microsecondsSinceEpoch}_${++_cropOutputCounter}$ext',
    );
    await outFile.writeAsBytes(response.bodyBytes, flush: true);
    return _ResolvedImageFile(outFile, isTempDownload: true);
  } catch (_) {
    return null;
  } finally {
    if (httpClient == null) {
      client.close();
    }
  }
}

Future<_ResolvedImageFile?> _resolveImageToLocalFileInternal(
  String imagePath, {
  DataService? dataService,
  String? inventoryId,
  http.Client? httpClient,
  Directory? tempDirectory,
}) async {
  final trimmed = imagePath.trim();
  if (trimmed.isEmpty) return null;

  if (_isAbsoluteFilePath(trimmed)) {
    final file = File(trimmed);
    if (await file.exists() && await file.length() > 0) {
      return _ResolvedImageFile(file);
    }
    return null;
  }

  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return _downloadUrlToTempFile(
      trimmed,
      httpClient: httpClient,
      tempDirectory: tempDirectory,
    );
  }

  if (dataService == null) return null;

  try {
    final resolvedPath = await dataService.getOrDownloadAttachment(
      trimmed,
      inventoryId,
    );
    if (resolvedPath.isNotEmpty) {
      final file = File(resolvedPath);
      if (await file.exists() && await file.length() > 0) {
        return _ResolvedImageFile(file);
      }
    }
  } catch (_) {
    // Fall back to local cache sync path or direct attachment URL below.
  }

  final syncPath = dataService.getLocalAttachmentPathSync(
    trimmed,
    inventoryId,
  );
  if (syncPath.isNotEmpty) {
    final file = File(syncPath);
    if (await file.exists() && await file.length() > 0) {
      return _ResolvedImageFile(file);
    }
  }

  if (dataService.mode == StorageMode.remote && dataService.serverConnected) {
    final url = dataService.getAttachmentUrl(trimmed, inventoryId);
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return _downloadUrlToTempFile(
        url,
        httpClient: httpClient,
        tempDirectory: tempDirectory,
      );
    }
  }

  return null;
}

Future<void> _tryDeleteTempFile(_ResolvedImageFile? resolved) async {
  if (resolved == null || !resolved.isTempDownload) return;
  try {
    if (await resolved.file.exists()) {
      await resolved.file.delete();
    }
  } catch (_) {}
}

/// Resolves an existing image reference ([imagePath]) into a readable local
/// [File] suitable for [ImageCropScreen].
///
/// Supports absolute local file paths, `http://` / `https://` URLs (downloaded
/// to a temporary directory), and relative [DataService] attachment filenames
/// (resolved via [DataService.getOrDownloadAttachment]).
Future<File?> resolveImageToLocalFile(
  String imagePath, {
  DataService? dataService,
  String? inventoryId,
  http.Client? httpClient,
  Directory? tempDirectory,
}) async {
  final resolved = await _resolveImageToLocalFileInternal(
    imagePath,
    dataService: dataService,
    inventoryId: inventoryId,
    httpClient: httpClient,
    tempDirectory: tempDirectory,
  );
  return resolved?.file;
}

/// Resolves an existing image reference ([imagePath]) to a local file and opens
/// [ImageCropScreen] with `showRetry: false`.
///
/// Returns the file path of the newly cropped JPEG (saved in a temporary
/// directory) ONLY if the user modified the crop area and confirmed with OK.
/// Returns `null` if the image could not be resolved, if the user canceled,
/// or if the user pressed OK without modifying the crop rectangle.
Future<String?> cropExistingImage(
  BuildContext context, {
  required String imagePath,
  DataService? dataService,
  String? inventoryId,
  http.Client? httpClient,
  Directory? outputDirectory,
  bool showErrorSnackBar = true,
}) async {
  DataService? effectiveDs = dataService;
  if (effectiveDs == null) {
    try {
      effectiveDs = Provider.of<DataService>(context, listen: false);
    } catch (_) {
      // DataService may not be in the widget tree for local/URL standalone calls.
    }
  }

  final resolved = await _resolveImageToLocalFileInternal(
    imagePath,
    dataService: effectiveDs,
    inventoryId: inventoryId,
    httpClient: httpClient,
    tempDirectory: outputDirectory,
  );

  if (!context.mounted) {
    await _tryDeleteTempFile(resolved);
    return null;
  }

  if (resolved == null) {
    if (showErrorSnackBar) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.l10n.cropPhotoError)),
      );
    }
    return null;
  }

  try {
    final result = await Navigator.of(context).push<ImageCropResult>(
      MaterialPageRoute<ImageCropResult>(
        fullscreenDialog: true,
        builder: (_) => ImageCropScreen(
          imagePath: resolved.file.path,
          showRetry: false,
          outputDirectory: outputDirectory,
        ),
      ),
    );

    if (result == null ||
        result.action != ImageCropAction.confirm ||
        !result.wasCropped ||
        result.imagePath == null) {
      return null;
    }
    return result.imagePath;
  } finally {
    await _tryDeleteTempFile(resolved);
  }
}

/// Captures a photo from the camera (or starts from [initialPhotoPath]) and
/// opens [ImageCropScreen] so the user can crop by dragging corners, retry
/// taking the photo, or confirm with OK.
Future<String?> captureAndCropPhoto(
  BuildContext context, {
  ImagePicker? picker,
  String? initialPhotoPath,
  Future<String?> Function()? capturePhoto,
}) async {
  final effectivePicker = picker ?? ImagePicker();
  final captureFn = capturePhoto ??
      () async {
        final photo = await effectivePicker.pickImage(
          source: ImageSource.camera,
          imageQuality: 80,
          maxWidth: 1920,
          maxHeight: 1920,
        );
        return photo?.path;
      };

  String? currentPhotoPath = initialPhotoPath;

  while (context.mounted) {
    currentPhotoPath ??= await captureFn();
    if (currentPhotoPath == null || !context.mounted) {
      return null;
    }

    final result = await Navigator.of(context).push<ImageCropResult>(
      MaterialPageRoute<ImageCropResult>(
        fullscreenDialog: true,
        builder: (_) => ImageCropScreen(imagePath: currentPhotoPath!),
      ),
    );

    if (result == null || result.action == ImageCropAction.cancel) {
      return null;
    }
    if (result.action == ImageCropAction.retry) {
      currentPhotoPath = null;
      continue;
    }
    if (result.action == ImageCropAction.confirm) {
      return result.imagePath;
    }
    return null;
  }

  return null;
}

class ImageCropScreen extends StatefulWidget {
  final String imagePath;
  final bool showRetry;
  final Directory? outputDirectory;

  const ImageCropScreen({
    super.key,
    required this.imagePath,
    this.showRetry = true,
    this.outputDirectory,
  });

  @override
  State<ImageCropScreen> createState() => _ImageCropScreenState();
}

class _ImageCropScreenState extends State<ImageCropScreen> {
  ui.Image? _decodedImage;
  bool _isLoading = true;
  bool _hasError = false;
  bool _isSaving = false;

  Rect _cropRect = fullNormalizedCropRect;
  CropHandle? _activeHandle;
  Rect _lastImageDisplayRect = Rect.zero;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  Future<void> _loadImage() async {
    try {
      final bytes = await File(widget.imagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();

      if (!mounted) {
        frame.image.dispose();
        return;
      }

      setState(() {
        _decodedImage?.dispose();
        _decodedImage = frame.image;
        _isLoading = false;
        _hasError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  @override
  void dispose() {
    _decodedImage?.dispose();
    super.dispose();
  }

  bool get _isCropped => isCropRectModified(_cropRect);

  void _resetCrop() {
    setState(() {
      _cropRect = fullNormalizedCropRect;
    });
  }

  Future<void> _confirmCrop() async {
    if (_isSaving) return;

    final image = _decodedImage;
    if (image == null || !_isCropped) {
      if (mounted) {
        Navigator.of(context).pop(
          ImageCropResult.confirm(widget.imagePath, wasCropped: false),
        );
      }
      return;
    }

    setState(() => _isSaving = true);

    try {
      final pixelRect =
          computeCropPixelRect(_cropRect, image.width, image.height);
      final cropW = pixelRect.width.round();
      final cropH = pixelRect.height.round();

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        image,
        pixelRect,
        Rect.fromLTWH(0, 0, cropW.toDouble(), cropH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final croppedImage = await picture.toImage(cropW, cropH);
      picture.dispose();

      final rgbaData =
          await croppedImage.toByteData(format: ui.ImageByteFormat.rawRgba);
      croppedImage.dispose();

      if (rgbaData == null) {
        throw StateError('Failed to extract cropped image bytes');
      }

      final jpegBytes = await compute(
        _encodeRgbaToJpeg,
        _JpegEncodeParams(
          rgbaBytes: rgbaData.buffer.asUint8List(),
          width: cropW,
          height: cropH,
        ),
      );

      final targetDir = widget.outputDirectory ?? await _resolveTempDirectory();
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      final outPath =
          '${targetDir.path}${Platform.pathSeparator}cropped_${DateTime.now().microsecondsSinceEpoch}_${++_cropOutputCounter}.jpg';
      final outFile = File(outPath);
      await outFile.writeAsBytes(jpegBytes, flush: true);

      if (mounted) {
        Navigator.of(context).pop(
          ImageCropResult.confirm(outFile.path, wasCropped: true),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.l10n.error}: $e')),
        );
      }
    }
  }

  void _handlePanStart(DragStartDetails details) {
    if (_isSaving || _lastImageDisplayRect.isEmpty) return;
    final cropScreenRect =
        normalizedCropToScreenRect(_cropRect, _lastImageDisplayRect);
    final handle = hitTestCropHandle(details.localPosition, cropScreenRect);
    if (handle != null) {
      setState(() => _activeHandle = handle);
    }
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    final handle = _activeHandle;
    if (handle == null || _isSaving || _lastImageDisplayRect.isEmpty) return;
    setState(() {
      _cropRect = applyCropDrag(
        _cropRect,
        handle,
        details.delta,
        _lastImageDisplayRect.size,
      );
    });
  }

  void _handlePanEnd([DragEndDetails? _]) {
    if (_activeHandle != null) {
      setState(() => _activeHandle = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: !_isSaving,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            elevation: 0,
            leading: IconButton(
              key: const Key('crop_cancel_button'),
              icon: const Icon(Icons.close),
              tooltip: l10n.cancel,
              onPressed: _isSaving
                  ? null
                  : () =>
                      Navigator.of(context).pop(const ImageCropResult.cancel()),
            ),
            title: Text(
              l10n.cropPhotoTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (_isCropped && !_isLoading && !_hasError)
                TextButton.icon(
                  key: const Key('crop_reset_button'),
                  onPressed: _isSaving ? null : _resetCrop,
                  icon: const Icon(Icons.restart_alt, color: Colors.white),
                  label: Text(
                    l10n.resetCrop,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: _buildCropWorkspace(),
              ),
              if (!_isLoading && !_hasError)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Text(
                    l10n.cropPhotoHint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                    ),
                  ),
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: widget.showRetry
                              ? const Key('crop_retry_button')
                              : const Key('crop_bottom_cancel_button'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white54),
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 8,
                            ),
                          ),
                          onPressed: _isSaving
                              ? null
                              : () => Navigator.of(context).pop(
                                    widget.showRetry
                                        ? const ImageCropResult.retry()
                                        : const ImageCropResult.cancel(),
                                  ),
                          icon: Icon(
                            widget.showRetry ? Icons.replay : Icons.close,
                          ),
                          label: Text(
                            widget.showRetry ? l10n.retry : l10n.cancel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('crop_ok_button'),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 8,
                            ),
                          ),
                          onPressed:
                              (_isSaving || _isLoading || _hasError)
                                  ? null
                                  : _confirmCrop,
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check),
                          label: Text(
                            l10n.ok,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCropWorkspace() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (_hasError || _decodedImage == null) {
      return const Center(
        child: Icon(
          Icons.broken_image,
          color: Colors.white54,
          size: 64,
        ),
      );
    }

    final image = _decodedImage!;
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());

    return LayoutBuilder(
      builder: (context, constraints) {
        final canvasSize = Size(constraints.maxWidth, constraints.maxHeight);
        final displayRect = computeImageDisplayRect(canvasSize, imageSize);
        _lastImageDisplayRect = displayRect;
        final cropScreenRect =
            normalizedCropToScreenRect(_cropRect, displayRect);

        return GestureDetector(
          key: const Key('crop_gesture_area'),
          behavior: HitTestBehavior.opaque,
          onPanStart: _handlePanStart,
          onPanUpdate: _handlePanUpdate,
          onPanEnd: _handlePanEnd,
          onPanCancel: _handlePanEnd,
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: displayRect,
                child: RawImage(
                  image: image,
                  fit: BoxFit.fill,
                ),
              ),
              Positioned.fill(
                child: CustomPaint(
                  painter: _CropOverlayPainter(
                    cropRect: cropScreenRect,
                    isDragging: _activeHandle != null,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  final Rect cropRect;
  final bool isDragging;

  const _CropOverlayPainter({
    required this.cropRect,
    required this.isDragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Semi-transparent scrim outside the crop rectangle
    final fullPath = Path()..addRect(Offset.zero & size);
    final cropPath = Path()..addRect(cropRect);
    final scrimPath =
        Path.combine(PathOperation.difference, fullPath, cropPath);
    canvas.drawPath(
      scrimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.6),
    );

    // Subtle rule-of-thirds grid inside the crop rectangle
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: isDragging ? 0.55 : 0.3)
      ..strokeWidth = 0.8;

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

    // Crisp outer border around the crop area
    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(cropRect, borderPaint);

    // Corner handles (drawn with dark shadow + bright white L-brackets)
    final armLen =
        (cropRect.shortestSide * 0.25).clamp(14.0, 26.0);
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.5
      ..strokeCap = StrokeCap.square;
    final handlePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.square;

    void drawCorner(Offset corner, double dxSign, double dySign) {
      final p1 = Offset(corner.dx + dxSign * armLen, corner.dy);
      final p2 = Offset(corner.dx, corner.dy + dySign * armLen);
      final path = Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(corner.dx, corner.dy)
        ..lineTo(p2.dx, p2.dy);
      canvas.drawPath(path, shadowPaint);
      canvas.drawPath(path, handlePaint);
    }

    drawCorner(cropRect.topLeft, 1, 1);
    drawCorner(cropRect.topRight, -1, 1);
    drawCorner(cropRect.bottomLeft, 1, -1);
    drawCorner(cropRect.bottomRight, -1, -1);

    // Subtle edge midpoint handles
    final edgeLen = (cropRect.shortestSide * 0.14).clamp(10.0, 18.0);
    final edgeShadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.45)
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round;
    final edgeHighlight = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    void drawEdgeTick(Offset a, Offset b) {
      canvas.drawLine(a, b, edgeShadow);
      canvas.drawLine(a, b, edgeHighlight);
    }

    final midX = cropRect.center.dx;
    final midY = cropRect.center.dy;
    drawEdgeTick(
      Offset(midX - edgeLen / 2, cropRect.top),
      Offset(midX + edgeLen / 2, cropRect.top),
    );
    drawEdgeTick(
      Offset(midX - edgeLen / 2, cropRect.bottom),
      Offset(midX + edgeLen / 2, cropRect.bottom),
    );
    drawEdgeTick(
      Offset(cropRect.left, midY - edgeLen / 2),
      Offset(cropRect.left, midY + edgeLen / 2),
    );
    drawEdgeTick(
      Offset(cropRect.right, midY - edgeLen / 2),
      Offset(cropRect.right, midY + edgeLen / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect ||
        oldDelegate.isDragging != isDragging;
  }
}
