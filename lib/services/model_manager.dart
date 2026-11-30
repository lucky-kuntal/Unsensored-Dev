import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/ai_model_info.dart';
import '../models/download_state.dart';
import 'device_capability_service.dart';
import 'gguf_inspector.dart';
import 'log_service.dart';
import 'wakelock_service.dart';

/// Manages the versioned Smart Model Registry, reliable resumable SHA-256
/// downloads, component dependencies, and validated local file imports.
class ModelManager extends GetxService {
  final catalog = <AiModelInfo>[].obs;
  final downloadedModels = <String>[].obs;
  final verifiedChecksums = <String, String>{}.obs; // filename -> sha256

  final activeDownloads = <String, DownloadState>{}.obs;
  final tick = 0.obs;

  final Map<String, http.Client> _activeClients = {};
  late String _modelsDir;

  Future<ModelManager> init({String? overrideModelsDir}) async {
    _modelsDir = overrideModelsDir ?? await _getModelsDir();
    await Directory(_modelsDir).create(recursive: true);
    await _loadCatalog();
    _loadVerifiedChecksums();
    await scanDownloaded();
    return this;
  }

  Future<String> _getModelsDir() async {
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      try {
        final execDir = Platform.resolvedExecutable;
        final usbShared =
            p.join(p.dirname(p.dirname(execDir)), 'Shared', 'models');
        if (await Directory(usbShared).exists()) {
          return usbShared;
        }
      } catch (_) {}
    }

    final appDir = await getApplicationDocumentsDirectory();
    final modelsDir = p.join(appDir.path, 'PortableAI', 'models');
    await Directory(modelsDir).create(recursive: true);
    return modelsDir;
  }

  String get modelsDir => _modelsDir;

  void _notifyUI() => tick.value++;

  void _loadVerifiedChecksums() {
    try {
      if (!Hive.isBoxOpen('models_meta')) return;
      final raw = Hive.box('models_meta').get('verified_sha256_map');
      if (raw is Map) {
        verifiedChecksums.assignAll(
          raw.map((k, v) => MapEntry(k.toString(), v.toString())),
        );
      }
    } catch (_) {}
  }

  void _saveVerifiedChecksum(String filename, String hash) {
    verifiedChecksums[filename] = hash;
    try {
      if (!Hive.isBoxOpen('models_meta')) return;
      Hive.box('models_meta')
          .put('verified_sha256_map', Map<String, String>.from(verifiedChecksums));
    } catch (_) {}
  }

  Future<void> _loadCatalog() async {
    try {
      final jsonStr = await rootBundle.loadString('assets/models_catalog.json');
      final list = jsonDecode(jsonStr) as List;
      catalog.value =
          list.map((j) => AiModelInfo.fromJson(j as Map<String, dynamic>)).toList();
    } catch (_) {}

    try {
      if (Hive.isBoxOpen('models_meta')) {
        final box = Hive.box('models_meta');
        final customList =
            box.get('custom_models', defaultValue: <dynamic>[]) as List;
        for (final raw in customList) {
          final model =
              AiModelInfo.fromJson(Map<String, dynamic>.from(raw as Map));
          if (!catalog.any((m) => m.id == model.id)) {
            catalog.add(model);
          }
        }
      }
    } catch (_) {}
  }

  /// Scans models directory for valid model containers (.gguf, .safetensors, .ckpt).
  Future<void> scanDownloaded() async {
    final dir = Directory(_modelsDir);
    if (!await dir.exists()) return;

    final files = await dir
        .list()
        .where((f) {
          if (f is! File) return false;
          final lower = f.path.toLowerCase();
          return lower.endsWith('.gguf') ||
              lower.endsWith('.safetensors') ||
              lower.endsWith('.ckpt');
        })
        .map((f) => p.basename(f.path))
        .toList();

    downloadedModels.value = files;
  }

  String getModelPath(dynamic modelOrFilename) {
    if (modelOrFilename is AiModelInfo) {
      return p.join(_modelsDir, modelOrFilename.filename);
    }
    return p.join(_modelsDir, modelOrFilename.toString());
  }

  String getModelPathByFilename(String filename) => p.join(_modelsDir, filename);

  bool isModelDownloaded(AiModelInfo model) =>
      downloadedModels.contains(model.filename) &&
      File(getModelPath(model)).existsSync();

  bool areRequiredComponentsDownloaded(AiModelInfo model) {
    for (final comp in model.requiredComponents) {
      if (comp.optional) continue;
      if (!File(getModelPathByFilename(comp.filename)).existsSync()) {
        return false;
      }
    }
    return true;
  }

  bool isDownloading(String filename) =>
      activeDownloads.containsKey(filename) &&
      activeDownloads[filename]!.isActive;

  DownloadState? getDownloadState(String filename) => activeDownloads[filename];

  /// Downloads primary artifact + required components atomically with HTTP Range
  /// resume, disk-space precheck, stall timeout, retries, and SHA-256 verification.
  Future<void> downloadModel(AiModelInfo model) async {
    if (isDownloading(model.filename)) return;

    WakelockService? wakelockService;
    try {
      wakelockService = Get.find<WakelockService>();
      wakelockService.enableForDownload(modelName: model.name);
    } catch (e) {
      debugPrint('WakelockService not available: $e');
    }

    // Verify free internal storage BEFORE starting a multi-GB transfer.
    try {
      final dev = Get.find<DeviceCapabilityService>().snapshot.value;
      final freeBytes = dev?.internalFreeBytes ?? -1;
      final needed = model.totalDownloadWithComponentsBytes;
      if (freeBytes > 0 && needed > 0 && freeBytes < needed + (400 * 1024 * 1024)) {
        final needGb = (needed / (1024 * 1024 * 1024)).toStringAsFixed(2);
        final availGb = (freeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2);
        throw FileSystemException(
          'Insufficient internal storage: requires $needGb GB (+400 MB reserve), only $availGb GB free.',
        );
      }
    } catch (e) {
      if (e is FileSystemException) rethrow;
    }

    final totalExpected = model.totalDownloadWithComponentsBytes > 0
        ? model.totalDownloadWithComponentsBytes.toDouble()
        : model.sizeGb * 1024 * 1024 * 1024;

    final state = DownloadState(
      filename: model.filename,
      totalBytes: totalExpected,
    );
    activeDownloads[model.filename] = state;
    _notifyUI();

    try {
      var cumulativePrefixBytes = 0;

      // 1. Download auxiliary components (if any) tracking cumulative progress
      for (final comp in model.requiredComponents) {
        if (state.isCancelled) return;
        final compPath = getModelPathByFilename(comp.filename);
        if (File(compPath).existsSync()) {
          cumulativePrefixBytes += comp.sizeBytes;
          state.receivedBytes = cumulativePrefixBytes.toDouble();
          _notifyUI();
          continue;
        }
        try {
          await _downloadSingleFileWithRetry(
            url: comp.url,
            destinationPath: compPath,
            expectedBytes: comp.sizeBytes,
            expectedSha256: comp.sha256,
            uiState: state,
            trackKey: model.filename,
            displayTitle: '${model.name} (${comp.role.toUpperCase()})',
            cumulativeOffsetBytes: cumulativePrefixBytes,
            wakelock: wakelockService,
          );
          cumulativePrefixBytes += comp.sizeBytes;
          state.receivedBytes = cumulativePrefixBytes.toDouble();
          _notifyUI();
        } catch (e) {
          if (!comp.optional) rethrow;
          state.totalBytes = math.max(
            (cumulativePrefixBytes + model.resolvedDownloadBytes).toDouble(),
            state.totalBytes - comp.sizeBytes,
          );
          try {
            Get.find<LogService>().warn(
              'Optional component ${comp.filename} skipped ($e); using embedded VAE.',
              source: 'Download',
            );
          } catch (_) {}
        }
      }

      if (state.isCancelled) return;

      // 2. Download main artifact with atomic SHA-256 verification
      await _downloadSingleFileWithRetry(
        url: model.url,
        destinationPath: getModelPath(model),
        expectedBytes: model.resolvedDownloadBytes,
        expectedSha256: model.sha256,
        uiState: state,
        trackKey: model.filename,
        displayTitle: model.name,
        cumulativeOffsetBytes: cumulativePrefixBytes,
        wakelock: wakelockService,
      );

      if (!state.isCancelled) {
        await scanDownloaded();
      }
      state.isActive = false;
      state.statusLabel = '';
      activeDownloads.remove(model.filename);
      _notifyUI();
    } catch (e) {
      state.isActive = false;
      state.statusLabel = '';
      activeDownloads.remove(model.filename);
      _notifyUI();
      rethrow;
    } finally {
      if (activeDownloads.isEmpty) {
        try {
          await wakelockService?.disable();
        } catch (_) {}
      }
    }
  }

  Future<void> _downloadSingleFileWithRetry({
    required String url,
    required String destinationPath,
    required int expectedBytes,
    required String? expectedSha256,
    required DownloadState uiState,
    required String trackKey,
    required String displayTitle,
    int cumulativeOffsetBytes = 0,
    WakelockService? wakelock,
  }) async {
    const maxAttempts = 5;
    Object? lastError;

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (uiState.isCancelled) return;
      try {
        await _downloadSingleFileOnce(
          url: url,
          destinationPath: destinationPath,
          expectedBytes: expectedBytes,
          expectedSha256: expectedSha256,
          uiState: uiState,
          trackKey: trackKey,
          displayTitle: displayTitle,
          cumulativeOffsetBytes: cumulativeOffsetBytes,
          wakelock: wakelock,
        );
        return;
      } catch (e) {
        lastError = e;
        if (uiState.isCancelled) return;
        uiState.statusLabel = '';
        // Only clear .part on true integrity mismatch or invalid container;
        // transient socket/timeout errors MUST preserve .part for HTTP Range resume.
        if (e.toString().contains('SHA-256') ||
            e.toString().contains('invalid model container')) {
          final partFile = File('$destinationPath.part');
          if (await partFile.exists()) await partFile.delete();
        }
        if (attempt < maxAttempts) {
          uiState.statusLabel = 'Reconnecting (${attempt + 1}/$maxAttempts)…';
          uiState.speedBytesPerSec = 0;
          _notifyUI();
          await Future.delayed(Duration(seconds: math.min(8, 2 * attempt)));
        }
      }
    }

    throw lastError ?? const HttpException('Download failed after retries.');
  }

  /// Sends GET following up to 5 HTTP 30x redirects explicitly so custom
  /// `Range` headers are preserved onto HuggingFace CDN/XetHub mirrors.
  Future<http.StreamedResponse> _sendWithRedirects(
    http.Client client,
    Uri initialUri, {
    required int startByte,
  }) async {
    var currentUri = initialUri;
    for (var hop = 0; hop < 6; hop++) {
      final request = http.Request('GET', currentUri)..followRedirects = false;
      if (startByte > 0) {
        request.headers['Range'] = 'bytes=$startByte-';
      }
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 45));

      final code = response.statusCode;
      if (code == 301 ||
          code == 302 ||
          code == 303 ||
          code == 307 ||
          code == 308) {
        final loc = response.headers['location'];
        await response.stream.drain<void>();
        if (loc == null || loc.isEmpty) {
          throw HttpException('Redirect $code without Location header');
        }
        currentUri = currentUri.resolve(loc);
        continue;
      }
      return response;
    }
    throw HttpException('Too many redirects downloading $initialUri');
  }

  static int? _parseTotalFromContentRange(String? header) {
    if (header == null || header.isEmpty) return null;
    final match = RegExp(r'bytes\s+(?:\*|\d+-\d+)/(\d+)', caseSensitive: false)
        .firstMatch(header);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  static int? _parseStartFromContentRange(String? header) {
    if (header == null || header.isEmpty) return null;
    final match = RegExp(r'bytes\s+(\d+)-\d+/(?:\d+|\*)', caseSensitive: false)
        .firstMatch(header);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  Future<void> _downloadSingleFileOnce({
    required String url,
    required String destinationPath,
    required int expectedBytes,
    required String? expectedSha256,
    required DownloadState uiState,
    required String trackKey,
    required String displayTitle,
    int cumulativeOffsetBytes = 0,
    WakelockService? wakelock,
  }) async {
    final partFile = File('$destinationPath.part');
    final client = http.Client();
    _activeClients[trackKey] = client;

    try {
      int existingBytes = 0;
      if (await partFile.exists()) {
        existingBytes = await partFile.length();
      }

      // Discard impossible oversized .part files left from corrupted writes.
      if (expectedBytes > 0 && existingBytes > expectedBytes) {
        await partFile.delete();
        existingBytes = 0;
      }

      uiState.statusLabel = '';

      // Fast path: if the .part file already equals expectedBytes on disk,
      // jump straight to background SHA-256 verification without hitting HTTP.
      bool alreadyComplete = expectedBytes > 0 && existingBytes == expectedBytes;

      if (!alreadyComplete) {
        final response = await _sendWithRedirects(
          client,
          Uri.parse(url),
          startByte: existingBytes,
        );

        final contentRange = response.headers['content-range'];
        final totalFromHeader = _parseTotalFromContentRange(contentRange);

        if (response.statusCode == 416) {
          await response.stream.drain<void>();
          final serverTotal = totalFromHeader ??
              (expectedBytes > 0 ? expectedBytes : null);
          if (existingBytes > 0 &&
              serverTotal != null &&
              existingBytes == serverTotal) {
            alreadyComplete = true;
            try {
              Get.find<LogService>().info(
                '${p.basename(destinationPath)}: HTTP 416 — partial file complete ($existingBytes B), skipping re-download.',
                source: 'Download',
              );
            } catch (_) {}
          } else {
            if (await partFile.exists()) await partFile.delete();
            throw HttpException(
              'Stale partial range ($existingBytes B vs ${serverTotal ?? "unknown"}); retrying fresh.',
              uri: Uri.parse(url),
            );
          }
        } else if (response.statusCode >= 400) {
          await response.stream.drain<void>();
          throw HttpException(
            'Download failed (HTTP ${response.statusCode})',
            uri: Uri.parse(url),
          );
        } else if (response.statusCode == 200 &&
            existingBytes > 0 &&
            response.contentLength != null &&
            response.contentLength == existingBytes) {
          // Server ignored Range and advertised the exact size we already have!
          await response.stream.drain<void>();
          alreadyComplete = true;
        }

        if (!alreadyComplete) {
          final rangeStart = _parseStartFromContentRange(contentRange);
          final isResumed = response.statusCode == 206 &&
              existingBytes > 0 &&
              (rangeStart == null || rangeStart == existingBytes);
          if (!isResumed) existingBytes = 0;

          final contentLength = response.contentLength ?? 0;
          final singleFileTotal = totalFromHeader ??
              ((existingBytes + contentLength) > 0
                  ? (existingBytes + contentLength)
                  : expectedBytes);
          final resolvedTotal = cumulativeOffsetBytes + singleFileTotal;

          if (resolvedTotal > 0 && uiState.totalBytes < resolvedTotal) {
            uiState.totalBytes = resolvedTotal.toDouble();
          }
          uiState.receivedBytes =
              (cumulativeOffsetBytes + existingBytes).toDouble();

          final sink = partFile.openWrite(
            mode: isResumed ? FileMode.append : FileMode.write,
          );

          var receivedBytes = existingBytes;
          final stopwatch = Stopwatch()..start();
          var lastSpeedCheck = 0;
          var lastSpeedBytes = existingBytes;

          try {
            await for (final chunk
                in response.stream.timeout(const Duration(seconds: 60))) {
              if (uiState.isCancelled) break;

              sink.add(chunk);
              receivedBytes += chunk.length;
              uiState.receivedBytes =
                  (cumulativeOffsetBytes + receivedBytes).toDouble();

              if (stopwatch.elapsedMilliseconds - lastSpeedCheck > 500) {
                final elapsed =
                    (stopwatch.elapsedMilliseconds - lastSpeedCheck) / 1000.0;
                final bytesDelta = receivedBytes - lastSpeedBytes;
                if (elapsed > 0) {
                  uiState.speedBytesPerSec = bytesDelta / elapsed;
                }
                lastSpeedCheck = stopwatch.elapsedMilliseconds;
                lastSpeedBytes = receivedBytes;
                _notifyUI();

                if (wakelock != null && uiState.totalBytes > 0) {
                  final progress = uiState.receivedBytes / uiState.totalBytes;
                  final speedMb = (uiState.speedBytesPerSec / (1024 * 1024))
                      .toStringAsFixed(1);
                  wakelock.updateDownloadProgress(
                    modelName: displayTitle,
                    progress: progress,
                    speedText: '$speedMb MB/s',
                  );
                }
              }
            }
          } finally {
            await sink.flush();
            await sink.close();
          }

          if (uiState.isCancelled) return;
          uiState.receivedBytes =
              (cumulativeOffsetBytes + receivedBytes).toDouble();
          _notifyUI();
        }
      }

      if (alreadyComplete) {
        final finalTotal = (cumulativeOffsetBytes + existingBytes).toDouble();
        if (finalTotal > uiState.totalBytes) {
          uiState.totalBytes = finalTotal;
        }
        uiState.receivedBytes = finalTotal;
        _notifyUI();
      }

      // Verify SHA-256 checksum on a background isolate so UI never freezes.
      if (expectedSha256 != null && expectedSha256.isNotEmpty) {
        uiState.statusLabel = 'Verifying SHA-256…';
        uiState.speedBytesPerSec = 0;
        _notifyUI();
        final actualSha = await computeFileSha256(partFile.path);
        if (actualSha.toLowerCase() != expectedSha256.toLowerCase()) {
          if (await partFile.exists()) await partFile.delete();
          throw FormatException(
            'SHA-256 checksum mismatch for ${p.basename(destinationPath)}. '
            'Expected ${expectedSha256.substring(0, 12)}…, got ${actualSha.substring(0, 12)}…',
          );
        }
        _saveVerifiedChecksum(p.basename(destinationPath), actualSha);
      }

      // Inspect binary container header before publishing
      uiState.statusLabel = 'Validating model header…';
      _notifyUI();
      final inspect = await ModelFileInspector.inspectFile(partFile.path);
      if (!inspect.isValid) {
        await partFile.delete();
        throw FormatException(
          inspect.error ?? 'Downloaded file has an invalid model container header.',
        );
      }

      final destFile = File(destinationPath);
      if (await destFile.exists()) {
        await destFile.delete();
      }
      await partFile.rename(destinationPath);
      uiState.statusLabel = '';
      _notifyUI();

      try {
        Get.find<LogService>().info(
          'Verified & stored ${p.basename(destinationPath)} (${inspect.architecture}/${inspect.quantizationLabel})',
          source: 'Download',
        );
      } catch (_) {}
    } finally {
      client.close();
      if (identical(_activeClients[trackKey], client)) {
        _activeClients.remove(trackKey);
      }
    }
  }

  /// Computes SHA-256 inside a background isolate with 1 MiB buffered reads
  /// so multi-GB checksum verification never stalls the Flutter UI isolate.
  static Future<String> computeFileSha256(String path) =>
      Isolate.run(() => _computeSha256Sync(path));

  static String _computeSha256Sync(String path) {
    final raf = File(path).openSync();
    final sink = _DigestSink();
    final input = sha256.startChunkedConversion(sink);
    try {
      final buffer = Uint8List(1024 * 1024);
      while (true) {
        final bytesRead = raf.readIntoSync(buffer);
        if (bytesRead <= 0) break;
        input.add(
          bytesRead == buffer.length
              ? buffer
              : Uint8List.sublistView(buffer, 0, bytesRead),
        );
      }
      input.close();
      return sink.value.toString();
    } finally {
      raf.closeSync();
    }
  }

  Future<bool> verifyDownloadedChecksum(AiModelInfo model) async {
    final path = getModelPath(model);
    if (!File(path).existsSync()) return false;
    final actual = await computeFileSha256(path);
    _saveVerifiedChecksum(model.filename, actual);
    if (model.sha256 == null || model.sha256!.isEmpty) return true;
    return actual.toLowerCase() == model.sha256!.toLowerCase();
  }

  void cancelDownload(String filename, {bool deletePartial = false}) {
    final state = activeDownloads[filename];
    if (state != null) {
      state.isCancelled = true;
      state.isActive = false;
    }
    _activeClients[filename]?.close();
    _activeClients.remove(filename);
    activeDownloads.remove(filename);

    if (deletePartial) {
      final part = File('${getModelPathByFilename(filename)}.part');
      if (part.existsSync()) {
        try {
          part.deleteSync();
        } catch (_) {}
      }
    }
    _notifyUI();
  }

  Future<void> deleteModel(String filename) async {
    final file = File(p.join(_modelsDir, filename));
    if (await file.exists()) await file.delete();
    final part = File('${file.path}.part');
    if (await part.exists()) await part.delete();
    verifiedChecksums.remove(filename);
    downloadedModels.remove(filename);
  }

  Future<void> moveModel(String sourcePath, String filename) async {
    final destPath = p.join(_modelsDir, filename);
    if (sourcePath == destPath) return;

    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) return;

    try {
      await sourceFile.rename(destPath);
    } catch (e) {
      await sourceFile.copy(destPath);
      await sourceFile.delete();
    }
    await scanDownloaded();
  }

  /// Imports + validates container headers before committing a model stream.
  Future<GgufInspectionResult> importModelFromStream({
    required String filename,
    required Stream<List<int>> stream,
    required int totalBytes,
    Function(double)? onProgress,
    bool Function()? checkCancelled,
  }) async {
    final destPath = p.join(_modelsDir, filename);
    final tempPath = '$destPath.import.part';
    final tempFile = File(tempPath);

    final sink = tempFile.openWrite();
    int copiedBytes = 0;
    bool wasCancelled = false;

    try {
      final mappedStream = stream.map((chunk) {
        if (checkCancelled?.call() == true) {
          throw const FormatException('CANCELLED');
        }
        copiedBytes += chunk.length;
        if (totalBytes > 0) {
          onProgress?.call(copiedBytes / totalBytes);
        }
        return chunk;
      });
      await sink.addStream(mappedStream);
    } on FormatException catch (e) {
      if (e.message == 'CANCELLED') {
        wasCancelled = true;
      } else {
        rethrow;
      }
    } finally {
      await sink.flush();
      await sink.close();
    }

    if (wasCancelled) {
      if (await tempFile.exists()) await tempFile.delete();
      return GgufInspectionResult(
        isValid: false,
        error: 'Import cancelled.',
        container: ModelFileContainer.unknown,
        fileSizeBytes: 0,
      );
    }

    final inspect = await ModelFileInspector.inspectFile(tempPath);
    if (!inspect.isValid) {
      if (await tempFile.exists()) await tempFile.delete();
      throw FormatException(
        inspect.error ?? 'Imported file failed GGUF/Safetensors header inspection.',
      );
    }

    final destFile = File(destPath);
    if (await destFile.exists()) await destFile.delete();
    await tempFile.rename(destPath);

    await scanDownloaded();
    return inspect;
  }

  Future<GgufInspectionResult> importModel(
    String sourcePath, {
    Function(double)? onProgress,
    bool Function()? checkCancelled,
  }) async {
    final filename = p.basename(sourcePath);
    final destPath = p.join(_modelsDir, filename);

    if (sourcePath != destPath) {
      final sourceFile = File(sourcePath);
      final totalBytes = await sourceFile.length();
      if (totalBytes == 0) {
        throw const FormatException('Selected file is empty (0 bytes).');
      }
      return importModelFromStream(
        filename: filename,
        stream: sourceFile.openRead(),
        totalBytes: totalBytes,
        onProgress: onProgress,
        checkCancelled: checkCancelled,
      );
    }

    final inspect = await ModelFileInspector.inspectFile(destPath);
    if (!inspect.isValid) {
      throw FormatException(inspect.error ?? 'Invalid model file.');
    }
    await scanDownloaded();
    return inspect;
  }

  void addCustomModel(AiModelInfo model) {
    if (!catalog.any((m) => m.id == model.id || m.filename == model.filename)) {
      catalog.add(model);
      _persistCustomModels();
    }
  }

  void removeCustomModel(String id) {
    catalog.removeWhere((m) => m.id == id);
    _persistCustomModels();
  }

  void _persistCustomModels() {
    if (!Hive.isBoxOpen('models_meta')) return;
    final box = Hive.box('models_meta');
    final customList =
        catalog.where((m) => m.isCustom).map((m) => m.toJson()).toList();
    box.put('custom_models', customList);
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
