import 'package:get/get.dart';
import 'package:hive/hive.dart';

import '../models/ai_model_info.dart';
import 'device_capability_service.dart';
import 'gguf_inspector.dart';
import 'memory_budget_manager.dart';

class ModelCompatibilityService extends GetxService {
  static const _verifiedBoxKey = 'verified_models_v1';

  final DeviceCapabilityService _device = Get.find<DeviceCapabilityService>();
  final MemoryBudgetManager _budget = Get.find<MemoryBudgetManager>();

  final verifiedModelIds = <String>{}.obs;

  Future<ModelCompatibilityService> init() async {
    try {
      if (Hive.isBoxOpen('models_meta')) {
        final box = Hive.box('models_meta');
        final raw = box.get(_verifiedBoxKey);
        if (raw is List) {
          verifiedModelIds.addAll(raw.map((e) => e.toString()));
        }
      }
    } catch (_) {}
    return this;
  }

  void markVerifiedOnCurrentDevice(String modelIdOrFilename) {
    verifiedModelIds.add(modelIdOrFilename);
    try {
      if (Hive.isBoxOpen('models_meta')) {
        Hive.box('models_meta').put(_verifiedBoxKey, verifiedModelIds.toList());
      }
    } catch (_) {}
  }

  ModelCompatibilityEvaluation evaluateCatalogModel(AiModelInfo model) {
    final s = _device.snapshot.value;
    final p = _device.capabilityProfile.value;
    final isVerified = verifiedModelIds.contains(model.id) ||
        verifiedModelIds.contains(model.filename);

    return model.evaluateCompatibility(
      snapshot: s,
      profile: p,
      hasBenchmarkPassOnCurrentDevice: isVerified,
    );
  }

  Future<({
    GgufInspectionResult inspection,
    MemoryBudgetPlan? budget,
    bool compatible,
    String summary,
  })> inspectAndValidateBeforeLoad({
    required String filePath,
    required int contextSize,
    required bool isImageModel,
  }) async {
    final inspection = await ModelFileInspector.inspectFile(filePath);
    if (!inspection.isValid) {
      return (
        inspection: inspection,
        budget: null,
        compatible: false,
        summary: inspection.error ?? 'Invalid model file header.',
      );
    }

    if (!isImageModel && inspection.detectedKind == ModelKind.image) {
      return (
        inspection: inspection,
        budget: null,
        compatible: false,
        summary:
            'This file is a diffusion checkpoint (${inspection.architecture}), not a GGUF LLM. Load it inside Image Studio instead.',
      );
    }

    if (isImageModel &&
        inspection.container == ModelFileContainer.gguf &&
        inspection.detectedKind == ModelKind.llm &&
        inspection.isSupportedLlmArchitecture) {
      return (
        inspection: inspection,
        budget: null,
        compatible: false,
        summary:
            'This file is a ${inspection.architecture} text LLM, not an image diffusion checkpoint.',
      );
    }

    final s = _device.snapshot.value;
    final p = _device.capabilityProfile.value;
    if (s == null || p == null) {
      return (
        inspection: inspection,
        budget: null,
        compatible: true,
        summary: 'Header valid (${inspection.architecture}, ${inspection.quantizationLabel}).',
      );
    }

    if (isImageModel) {
      final budget = _budget.evaluateDiffusionBudget(
        snapshot: s,
        profile: p,
        totalModelBytes: inspection.fileSizeBytes,
        width: 512,
        height: 512,
      );
      return (
        inspection: inspection,
        budget: budget,
        compatible: budget.fits,
        summary: budget.reason,
      );
    }

    return (
      inspection: inspection,
      budget: null,
      compatible: true,
      summary:
          'Verified ${inspection.architecture} (${inspection.quantizationLabel}, '
          '${inspection.tensorCount} tensors).',
    );
  }
}
