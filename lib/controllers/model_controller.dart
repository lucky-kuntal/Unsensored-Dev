import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:get/get.dart';

import '../design/design.dart';
import '../models/ai_model_info.dart';
import '../models/download_state.dart';
import '../services/chat_storage_service.dart';
import '../services/device_capability_service.dart';
import '../services/gguf_inspector.dart';
import '../services/image_generation_service.dart';
import '../services/llm_service.dart';
import '../services/log_service.dart';
import '../services/model_manager.dart';

class ModelController extends GetxController {
  final ModelManager _manager = Get.find<ModelManager>();
  final LlmService _llm = Get.find<LlmService>();
  final ChatStorageService _storage = Get.find<ChatStorageService>();

  final selectedModelFilename = RxnString();
  final selectedImageModelId = RxnString();
  final loadingModelFilename = RxnString();
  final isLoadingModel = false.obs;
  final isImportingModel = false.obs;
  final loadingStatusMsg = ''.obs;
  final loadingProgress = 0.0.obs;
  final loadError = ''.obs;

  List<AiModelInfo> get catalog => _manager.catalog;
  List<AiModelInfo> get llmCatalog =>
      _manager.catalog.where((m) => m.isLlm).toList(growable: false);
  List<AiModelInfo> get imageCatalog =>
      _manager.catalog.where((m) => m.isImage).toList(growable: false);
  List<String> get downloadedModels => _manager.downloadedModels;
  bool get isModelLoaded => _llm.isLoaded.value;
  double get tokensPerSecond => _llm.tokensPerSecond.value;

  @override
  void onInit() {
    super.onInit();
    final lastId = _storage.lastModelId;
    if (lastId.isNotEmpty) {
      selectedModelFilename.value = lastId;
    }
    final lastImg = _storage.lastImageModelId;
    if (lastImg.isNotEmpty) {
      selectedImageModelId.value = lastImg;
    }

    ever(_llm.loadingProgress, (double progress) {
      loadingProgress.value = progress;
    });
    ever(_llm.loadingStatusMsg, (String msg) {
      if (msg.isNotEmpty) {
        loadingStatusMsg.value = msg;
      }
    });
  }

  bool isDownloading(String filename) => _manager.isDownloading(filename);

  DownloadState? getDownloadState(String filename) =>
      _manager.getDownloadState(filename);

  bool isModelDownloaded(AiModelInfo model) =>
      _manager.isModelDownloaded(model);

  AiModelInfo? getModelInfo(String filename) {
    try {
      return catalog.firstWhere((m) => m.filename == filename);
    } catch (_) {
      return null;
    }
  }

  AiModelInfo? getModelById(String id) {
    try {
      return catalog.firstWhere((m) => m.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<void> downloadModel(AiModelInfo model) async {
    final confirmed = await _confirmLargeModel(model.sizeGb, model: model);
    if (!confirmed) return;

    LogService? log;
    try {
      log = Get.find<LogService>();
    } catch (_) {}
    log?.info(
      'Starting download: ${model.name} (${model.sizeGb} GB)',
      source: 'Download',
    );
    try {
      await _manager.downloadModel(model);
      log?.info('Download complete: ${model.name}', source: 'Download');
      Get.snackbar(
        'Verified & Downloaded',
        '${model.name} passed integrity verification and is ready.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      log?.error('Download failed: ${model.name} — $e', source: 'Download');
      Get.snackbar(
        'Download Failed',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  void cancelDownload(String filename, {bool deletePartial = false}) {
    _manager.cancelDownload(filename, deletePartial: deletePartial);
  }

  Future<void> deleteModel(String filename) async {
    await _manager.deleteModel(filename);
    if (selectedModelFilename.value == filename) {
      await _llm.unloadModel();
      selectedModelFilename.value = null;
    }
  }

  Future<void> deleteCustomModel(AiModelInfo model) async {
    await _manager.deleteModel(model.filename);
    _manager.removeCustomModel(model.id);
    if (selectedModelFilename.value == model.filename) {
      await _llm.unloadModel();
      selectedModelFilename.value = null;
    }
  }

  /// Loads either an LLM or an Image Diffusion model cleanly through the
  /// corresponding verified native runtime.
  Future<void> loadModel(String filename) async {
    final info = getModelInfo(filename);
    if (info != null && info.isImage) {
      await loadImageModel(info);
      return;
    }

    if (isLoadingModel.value) {
      cancelLoadModel();
      await Future.delayed(const Duration(milliseconds: 200));
    }

    loadingModelFilename.value = filename;
    isLoadingModel.value = true;
    loadingStatusMsg.value = 'Inspecting GGUF & checking memory budget...';
    loadingProgress.value = 0.0;
    loadError.value = '';

    try {
      final path = _manager.getModelPathByFilename(filename);
      final file = File(path);
      if (await file.exists()) {
        final inspect = await ModelFileInspector.inspectFile(path);
        if (inspect.isValid && inspect.detectedKind == ModelKind.image) {
          final synthetic = AiModelInfo(
            id: info?.id ?? 'img_$filename',
            name: info?.name ?? inspect.modelName,
            filename: filename,
            url: info?.url ?? 'local',
            sizeGb: inspect.fileSizeBytes / (1024 * 1024 * 1024),
            minRamGb: 4,
            label: 'IMAGE',
            badge: inspect.quantizationLabel,
            systemPrompt: '',
            kind: ModelKind.image,
            architecture: inspect.architecture,
            runtimeCompatibility: 'stable_diffusion_cpp',
            format: inspect.container.name,
            quantization: inspect.quantizationLabel,
          );
          await _loadImageModelInternal(synthetic, path);
          return;
        }

        final sizeGb = (await file.length()) / (1024 * 1024 * 1024);
        final confirmed = await _confirmLargeModel(sizeGb, model: info);
        if (!confirmed) {
          cancelLoadModel();
          return;
        }
      }

      await _llm.loadModel(path);
      if (!_llm.isLoaded.value && loadingModelFilename.value == null) return;

      selectedModelFilename.value = filename;
      _storage.lastModelId = filename;
    } catch (e) {
      loadError.value = e.toString();
      try {
        Get.find<LogService>()
            .error('Load failed: $filename — $e', source: 'Model');
      } catch (_) {}
      Get.snackbar(
        'Cannot Load Model',
        e.toString().replaceFirst(RegExp(r'^(Exception|Bad state|FormatException):\s*'), ''),
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 5),
      );
    } finally {
      isLoadingModel.value = false;
      loadingStatusMsg.value = '';
      loadingProgress.value = 0.0;
      loadingModelFilename.value = null;
    }
  }

  Future<void> loadImageModel(AiModelInfo model) async {
    loadingModelFilename.value = model.filename;
    isLoadingModel.value = true;
    loadingStatusMsg.value = 'Loading image checkpoint...';
    loadingProgress.value = 0.2;
    loadError.value = '';
    try {
      await _loadImageModelInternal(model, _manager.getModelPath(model));
      Get.snackbar(
        'Ready in Studio',
        '${model.name} loaded. Switch to the Studio tab to generate images.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      loadError.value = '$e';
      Get.snackbar(
        'Image Model Load Failed',
        '$e',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 5),
      );
    } finally {
      isLoadingModel.value = false;
      loadingStatusMsg.value = '';
      loadingProgress.value = 0.0;
      loadingModelFilename.value = null;
    }
  }

  Future<void> _loadImageModelInternal(AiModelInfo model, String path) async {
    final imgService = Get.find<ImageGenerationService>();
    final comps = <String>[
      for (final c in model.requiredComponents)
        if (File(_manager.getModelPathByFilename(c.filename)).existsSync())
          _manager.getModelPathByFilename(c.filename),
    ];
    await imgService.loadModel(
      model: model,
      checkpointPath: path,
      componentPaths: comps,
    );
    selectedImageModelId.value = model.id;
    _storage.lastImageModelId = model.id;
  }

  void cancelLoadModel() {
    _llm.cancelLoading();
    isLoadingModel.value = false;
    loadingStatusMsg.value = '';
    loadingProgress.value = 0.0;
    loadingModelFilename.value = null;
  }

  void cancelImport() {
    isImportingModel.value = false;
    loadingStatusMsg.value = '';
    loadingProgress.value = 0.0;
    loadingModelFilename.value = null;
  }

  Future<void> unloadCurrentModel() async {
    await _llm.unloadModel();
  }

  Future<void> unloadModel() async {
    await _llm.unloadModel();
    selectedModelFilename.value = null;
  }

  Future<void> clearCache() async {
    try {
      await FilePicker.platform.clearTemporaryFiles();
      Get.snackbar(
        'Cache Cleared',
        'Temporary files have been removed.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Clear Failed',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Timer? _pulseTimer;
  final _pulseMessages = [
    'Staging selected file safely...',
    'Reading container headers & tensors...',
    'Checking architecture compatibility...',
  ];
  int _pulseIndex = 0;

  void _startCachingPulse() {
    _stopCachingPulse();
    _pulseIndex = 0;
    loadingStatusMsg.value = _pulseMessages[0];
    _pulseTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      _pulseIndex = (_pulseIndex + 1) % _pulseMessages.length;
      loadingStatusMsg.value = _pulseMessages[_pulseIndex];
    });
  }

  void _stopCachingPulse() {
    _pulseTimer?.cancel();
    _pulseTimer = null;
  }

  Future<bool> _confirmLargeModel(double sizeGb, {AiModelInfo? model}) async {
    double safeGb = ChatStorageService.deviceRamGb >= 10.0 ? 6.5 : 3.2;
    try {
      final cap = Get.find<DeviceCapabilityService>().capabilityProfile.value;
      if (cap != null) {
        safeGb = cap.safeInferenceMemoryGb;
      }
    } catch (_) {}

    final estRuntimeGb = model != null
        ? model.resolvedRuntimeMemoryBytes / (1024 * 1024 * 1024)
        : sizeGb * 1.25;

    if (estRuntimeGb <= safeGb) return true;

    final ctx = Get.context;
    if (ctx == null) return true;

    final ok = await showGlassAlert<bool>(
      context: ctx,
      title: 'Tight Memory Budget',
      message:
          'Requires ~${estRuntimeGb.toStringAsFixed(1)} GB working memory while safe free headroom is ~${safeGb.toStringAsFixed(1)} GB. Proceed anyway?',
      actions: const [
        GlassAlertAction(label: 'Cancel', value: false),
        GlassAlertAction(label: 'Proceed', value: true, isDefault: true),
      ],
    );
    return ok == true;
  }

  /// Imports and validates a local `.gguf`, `.safetensors`, or `.ckpt` file.
  Future<void> importModelFromFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        onFileLoading: (FilePickerStatus status) {
          if (status == FilePickerStatus.picking) {
            loadingModelFilename.value = 'Selected File';
            isImportingModel.value = true;
            loadingProgress.value = 0.0;
            _startCachingPulse();
          }
        },
      );

      if (result != null && result.files.isNotEmpty) {
        _stopCachingPulse();
        final file = result.files.single;
        final name = file.name;
        final lower = name.toLowerCase();

        if (!lower.endsWith('.gguf') &&
            !lower.endsWith('.safetensors') &&
            !lower.endsWith('.ckpt')) {
          Get.snackbar(
            'Unsupported File',
            'Select a valid .gguf, .safetensors, or .ckpt model file.',
            snackPosition: SnackPosition.BOTTOM,
          );
          return;
        }

        final sizeGb = file.size / (1024 * 1024 * 1024);
        final confirmed = await _confirmLargeModel(sizeGb);
        if (!confirmed) return;

        loadingModelFilename.value = name;
        isImportingModel.value = true;
        loadingStatusMsg.value = 'Inspecting & importing $name...';
        loadingProgress.value = 0.0;

        late GgufInspectionResult inspect;
        if (file.path != null) {
          inspect = await _manager.importModel(
            file.path!,
            onProgress: (p) => loadingProgress.value = p,
            checkCancelled: () => !isImportingModel.value,
          );
        } else if (file.readStream != null) {
          inspect = await _manager.importModelFromStream(
            filename: name,
            stream: file.readStream!,
            totalBytes: file.size,
            onProgress: (p) => loadingProgress.value = p,
            checkCancelled: () => !isImportingModel.value,
          );
        } else {
          throw const FormatException('Could not access picked file stream.');
        }

        if (!isImportingModel.value) return;

        _registerInspectedCustomModel(name, sizeGb, inspect);
        Get.snackbar(
          'Verified & Imported',
          '${inspect.architecture} (${inspect.quantizationLabel}) imported as ${inspect.detectedKind.name.toUpperCase()}.',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      Get.snackbar(
        'Import Rejected',
        e.toString().replaceFirst('FormatException: ', ''),
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 5),
      );
    } finally {
      _stopCachingPulse();
      isImportingModel.value = false;
      loadingStatusMsg.value = '';
      loadingProgress.value = 0.0;
      loadingModelFilename.value = null;

      try {
        await FilePicker.platform.clearTemporaryFiles();
      } catch (_) {}
    }
  }

  Future<void> importFromDirectory() async {
    try {
      final dirPath = await FilePicker.platform.getDirectoryPath();
      if (dirPath == null) return;

      final dir = Directory(dirPath);
      final files = await dir
          .list(recursive: true)
          .where((f) {
            if (f is! File) return false;
            final lower = f.path.toLowerCase();
            return lower.endsWith('.gguf') || lower.endsWith('.safetensors');
          })
          .toList();

      if (files.isEmpty) {
        Get.snackbar(
          'No Models Found',
          'No .gguf or .safetensors files found in that folder.',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }

      var imported = 0;
      for (var i = 0; i < files.length; i++) {
        final file = files[i] as File;
        final sizeGb = (await file.length()) / (1024 * 1024 * 1024);
        final confirmed = await _confirmLargeModel(sizeGb);
        if (!confirmed) continue;

        final fileName = file.uri.pathSegments.last;
        loadingModelFilename.value = fileName;
        isImportingModel.value = true;
        loadingStatusMsg.value =
            'Validating ${i + 1} of ${files.length}: $fileName';
        loadingProgress.value = 0.0;

        try {
          final inspect = await _manager.importModel(
            file.path,
            onProgress: (p) => loadingProgress.value = p,
            checkCancelled: () => !isImportingModel.value,
          );
          if (!isImportingModel.value) return;
          _registerInspectedCustomModel(fileName, sizeGb, inspect);
          imported++;
        } catch (e) {
          try {
            Get.find<LogService>().warn(
              'Skipped invalid file $fileName during directory import: $e',
              source: 'Import',
            );
          } catch (_) {}
        }
      }

      Get.snackbar(
        'Import Complete',
        '$imported verified model(s) imported.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Import Error', '$e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isImportingModel.value = false;
      loadingStatusMsg.value = '';
      loadingProgress.value = 0.0;
      loadingModelFilename.value = null;
    }
  }

  void _registerInspectedCustomModel(
    String name,
    double sizeGb,
    GgufInspectionResult inspect,
  ) {
    if (_manager.catalog.any((m) => m.filename == name)) return;
    final cleanName = name.replaceAll(
      RegExp(r'\.(gguf|safetensors|ckpt)$', caseSensitive: false),
      '',
    );
    final customModel = AiModelInfo(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: inspect.modelName.isNotEmpty ? inspect.modelName : cleanName,
      filename: name,
      url: 'local',
      sizeGb: double.parse(sizeGb.toStringAsFixed(2)),
      downloadSizeBytes: inspect.fileSizeBytes,
      minRamGb: (sizeGb * 1.35).ceil().clamp(2, 16),
      label: inspect.detectedKind == ModelKind.image ? 'IMAGE' : 'CUSTOM',
      badge: '${inspect.architecture.toUpperCase()} · ${inspect.quantizationLabel}',
      systemPrompt: 'You are a helpful, direct local AI assistant.',
      kind: inspect.detectedKind,
      architecture: inspect.architecture,
      runtimeCompatibility: inspect.detectedKind == ModelKind.image
          ? 'stable_diffusion_cpp'
          : 'llama_cpp',
      format: inspect.container.name,
      quantization: inspect.quantizationLabel,
      license: 'User Provided',
    );
    _manager.addCustomModel(customModel);
  }

  Future<void> addCustomUrlModel({
    required String name,
    required String url,
  }) async {
    final uri = Uri.parse(url);
    var filename = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
    final lower = filename.toLowerCase();
    if (!lower.endsWith('.gguf') && !lower.endsWith('.safetensors')) {
      filename =
          '${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}.gguf';
    }

    var sizeGb = 0.0;
    var sizeBytes = 0;
    try {
      final client = HttpClient();
      final request = await client.headUrl(uri);
      final response = await request.close();
      final contentLength = response.contentLength;
      client.close();
      if (contentLength > 0) {
        sizeBytes = contentLength;
        sizeGb = double.parse(
          (contentLength / (1024 * 1024 * 1024)).toStringAsFixed(2),
        );
      }
    } catch (_) {}

    final isImg = filename.toLowerCase().endsWith('.safetensors') ||
        name.toLowerCase().contains('diffusion') ||
        name.toLowerCase().contains('sd');

    final minRam = sizeGb > 0 ? (((sizeGb * 1.3) / 2).ceil() * 2).clamp(4, 16) : 4;

    final model = AiModelInfo(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      filename: filename,
      url: url,
      sizeGb: sizeGb,
      downloadSizeBytes: sizeBytes,
      minRamGb: minRam,
      label: isImg ? 'IMAGE' : 'CUSTOM',
      badge: 'USER ADDED',
      systemPrompt: '',
      kind: isImg ? ModelKind.image : ModelKind.llm,
      runtimeCompatibility:
          isImg ? 'stable_diffusion_cpp' : 'llama_cpp',
      format: filename.toLowerCase().endsWith('.safetensors')
          ? 'safetensors'
          : 'gguf',
    );

    _manager.addCustomModel(model);
    final sizeStr = sizeGb > 0 ? ' ($sizeGb GB)' : '';
    Get.snackbar(
      'Model Added',
      '$name$sizeStr added to your library!',
      snackPosition: SnackPosition.BOTTOM,
    );
  }
}
