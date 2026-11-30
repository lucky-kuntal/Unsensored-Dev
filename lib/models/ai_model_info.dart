import 'device_profile.dart';

enum ModelKind { llm, image }

enum ModelCompatibilityStatus {
  verifiedCompatible,
  expectedCompatible,
  experimental,
  insufficientResources,
  unsupportedArchitecture,
  notYetTested,
}

enum ContentSuitability {
  general,
  matureUncensored,
  restricted,
}

class ModelComponentSpec {
  final String role; // taesd, vae, clip_l, clip_g, t5xxl, llm, projector
  final String filename;
  final String url;
  final int sizeBytes;
  final String? sha256;
  final bool optional;

  const ModelComponentSpec({
    required this.role,
    required this.filename,
    required this.url,
    required this.sizeBytes,
    this.sha256,
    this.optional = false,
  });

  factory ModelComponentSpec.fromJson(Map<String, dynamic> json) {
    return ModelComponentSpec(
      role: json['role'] as String? ?? 'component',
      filename: json['filename'] as String? ?? '',
      url: json['url'] as String? ?? '',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      sha256: json['sha256'] as String?,
      optional: json['optional'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'role': role,
        'filename': filename,
        'url': url,
        'sizeBytes': sizeBytes,
        if (sha256 != null) 'sha256': sha256,
        if (optional) 'optional': true,
      };
}

class ModelCompatibilityEvaluation {
  final ModelCompatibilityStatus status;
  final String reason;
  final int estimatedRuntimeBytes;
  final bool canLoad;

  const ModelCompatibilityEvaluation({
    required this.status,
    required this.reason,
    required this.estimatedRuntimeBytes,
    required this.canLoad,
  });

  String get badgeLabel => switch (status) {
        ModelCompatibilityStatus.verifiedCompatible => 'Verified compatible',
        ModelCompatibilityStatus.expectedCompatible => 'Expected compatible',
        ModelCompatibilityStatus.experimental => 'Experimental',
        ModelCompatibilityStatus.insufficientResources =>
          'Insufficient resources',
        ModelCompatibilityStatus.unsupportedArchitecture =>
          'Unsupported architecture',
        ModelCompatibilityStatus.notYetTested => 'Not yet tested',
      };
}

/// Represents a downloadable/loadable AI model (LLM or Image) in Unsensored Dev.
class AiModelInfo {
  final String id;
  final String name;
  final String filename;
  final String url;
  final double sizeGb;
  final int minRamGb;
  final String label; // UNCENSORED / STANDARD / CUSTOM / IMAGE
  final String badge; // RECOMMENDED, FASTEST, SD-TURBO, etc.
  final String systemPrompt;
  final bool recommended;

  // ── Smart Registry v2 metadata ─────────────────────────────────
  final ModelKind kind;
  final String architecture;
  final String runtimeCompatibility; // llama_cpp | stable_diffusion_cpp
  final String format; // gguf | safetensors | ckpt
  final String quantization;
  final int downloadSizeBytes;
  final int estimatedRuntimeMemoryBytes;
  final List<ModelComponentSpec> requiredComponents;
  final List<String> supportedAbis;
  final String license;
  final String? sha256;
  final List<String> supportedFeatures;
  final List<String> testedDeviceProfiles;
  final ContentSuitability contentSuitability;
  final bool isExperimental;
  final int? defaultSteps;
  final double? defaultCfgScale;
  final int? defaultWidth;
  final int? defaultHeight;
  final bool isDistilled;

  const AiModelInfo({
    required this.id,
    required this.name,
    required this.filename,
    required this.url,
    required this.sizeGb,
    required this.minRamGb,
    required this.label,
    required this.badge,
    required this.systemPrompt,
    this.recommended = false,
    this.kind = ModelKind.llm,
    this.architecture = 'unknown',
    this.runtimeCompatibility = 'llama_cpp',
    this.format = 'gguf',
    this.quantization = 'Q4_K_M',
    int? downloadSizeBytes,
    int? estimatedRuntimeMemoryBytes,
    this.requiredComponents = const [],
    this.supportedAbis = const ['arm64-v8a'],
    this.license = 'See upstream repository',
    this.sha256,
    this.supportedFeatures = const ['chat', 'streaming'],
    this.testedDeviceProfiles = const [],
    this.contentSuitability = ContentSuitability.matureUncensored,
    this.isExperimental = false,
    this.defaultSteps,
    this.defaultCfgScale,
    this.defaultWidth,
    this.defaultHeight,
    this.isDistilled = false,
  })  : downloadSizeBytes =
            downloadSizeBytes ?? 0,
        estimatedRuntimeMemoryBytes =
            estimatedRuntimeMemoryBytes ?? 0;

  int get resolvedDownloadBytes => downloadSizeBytes > 0
      ? downloadSizeBytes
      : (sizeGb * 1024 * 1024 * 1024).round();

  int get resolvedRuntimeMemoryBytes => estimatedRuntimeMemoryBytes > 0
      ? estimatedRuntimeMemoryBytes
      : ((resolvedDownloadBytes * (isImage ? 1.38 : 1.24)) +
              (isImage ? 620 * 1024 * 1024 : 380 * 1024 * 1024))
          .round();

  int get totalDownloadWithComponentsBytes {
    var sum = resolvedDownloadBytes;
    for (final c in requiredComponents) {
      sum += c.sizeBytes;
    }
    return sum;
  }

  factory AiModelInfo.fromJson(Map<String, dynamic> json) {
    final kindStr = (json['kind'] as String? ?? 'llm').toLowerCase();
    final kind = kindStr == 'image' ? ModelKind.image : ModelKind.llm;
    final suitStr =
        (json['contentSuitability'] as String? ?? '').toLowerCase();
    final label = json['label'] as String? ?? 'STANDARD';
    final suitability = switch (suitStr) {
      'general' => ContentSuitability.general,
      'restricted' => ContentSuitability.restricted,
      'mature_uncensored' => ContentSuitability.matureUncensored,
      _ => label == 'UNCENSORED'
          ? ContentSuitability.matureUncensored
          : ContentSuitability.general,
    };

    return AiModelInfo(
      id: json['id'] as String,
      name: json['name'] as String,
      filename: json['filename'] as String,
      url: json['url'] as String? ?? '',
      sizeGb: (json['sizeGb'] as num).toDouble(),
      minRamGb: (json['minRamGb'] as num?)?.toInt() ?? 4,
      label: label,
      badge: json['badge'] as String? ?? '',
      systemPrompt: json['systemPrompt'] as String? ?? '',
      recommended: json['recommended'] as bool? ?? false,
      kind: kind,
      architecture: json['architecture'] as String? ?? 'unknown',
      runtimeCompatibility: json['runtimeCompatibility'] as String? ??
          (kind == ModelKind.image ? 'stable_diffusion_cpp' : 'llama_cpp'),
      format: json['format'] as String? ?? 'gguf',
      quantization: json['quantization'] as String? ?? 'Q4_K_M',
      downloadSizeBytes: (json['downloadSizeBytes'] as num?)?.toInt() ?? 0,
      estimatedRuntimeMemoryBytes:
          (json['estimatedRuntimeMemoryBytes'] as num?)?.toInt() ?? 0,
      requiredComponents: (json['requiredComponents'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(ModelComponentSpec.fromJson)
          .toList(growable: false),
      supportedAbis: (json['supportedAbis'] as List<dynamic>? ?? ['arm64-v8a'])
          .map((e) => e.toString())
          .toList(growable: false),
      license: json['license'] as String? ?? 'Check model card',
      sha256: json['sha256'] as String?,
      supportedFeatures:
          (json['supportedFeatures'] as List<dynamic>? ?? const ['chat'])
              .map((e) => e.toString())
              .toList(growable: false),
      testedDeviceProfiles:
          (json['testedDeviceProfiles'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(growable: false),
      contentSuitability: suitability,
      isExperimental: json['experimental'] as bool? ?? false,
      defaultSteps: (json['defaultSteps'] as num?)?.toInt(),
      defaultCfgScale: (json['defaultCfgScale'] as num?)?.toDouble(),
      defaultWidth: (json['defaultWidth'] as num?)?.toInt(),
      defaultHeight: (json['defaultHeight'] as num?)?.toInt(),
      isDistilled: json['distilled'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'filename': filename,
        'url': url,
        'sizeGb': sizeGb,
        'minRamGb': minRamGb,
        'label': label,
        'badge': badge,
        'systemPrompt': systemPrompt,
        'recommended': recommended,
        'kind': kind.name,
        'architecture': architecture,
        'runtimeCompatibility': runtimeCompatibility,
        'format': format,
        'quantization': quantization,
        'downloadSizeBytes': downloadSizeBytes,
        'estimatedRuntimeMemoryBytes': estimatedRuntimeMemoryBytes,
        'requiredComponents':
            requiredComponents.map((c) => c.toJson()).toList(),
        'supportedAbis': supportedAbis,
        'license': license,
        if (sha256 != null) 'sha256': sha256,
        'supportedFeatures': supportedFeatures,
        'testedDeviceProfiles': testedDeviceProfiles,
        'contentSuitability': switch (contentSuitability) {
          ContentSuitability.general => 'general',
          ContentSuitability.matureUncensored => 'mature_uncensored',
          ContentSuitability.restricted => 'restricted',
        },
        'experimental': isExperimental,
        if (defaultSteps != null) 'defaultSteps': defaultSteps,
        if (defaultCfgScale != null) 'defaultCfgScale': defaultCfgScale,
        if (defaultWidth != null) 'defaultWidth': defaultWidth,
        if (defaultHeight != null) 'defaultHeight': defaultHeight,
        'distilled': isDistilled,
      };

  bool get isUncensored => label == 'UNCENSORED';
  bool get isStandard => label == 'STANDARD';
  bool get isCustom => label == 'CUSTOM';
  bool get isImage => kind == ModelKind.image;
  bool get isLlm => kind == ModelKind.llm;

  bool isCompatibleWithAbis(List<String> deviceAbis) {
    if (deviceAbis.isEmpty) return true;
    // Standard GGUF & Safetensors model weights run cleanly on both ARM64 mobile
    // and desktop x86_64 unless explicitly pinned to a restricted native-only target.
    final isDesktopX64 = deviceAbis.any((d) {
      final dl = d.toLowerCase();
      return dl.contains('x86_64') || dl.contains('amd64') || dl.contains('win64');
    });
    if (isDesktopX64 && !supportedAbis.contains('x86_blocked')) {
      return true;
    }
    return supportedAbis.any(
      (req) => deviceAbis.any(
        (dev) => dev.toLowerCase().contains(req.toLowerCase().replaceAll('-v8a', '')),
      ),
    );
  }

  /// Evaluates honest runtime compatibility on the given snapshot & profile.
  ModelCompatibilityEvaluation evaluateCompatibility({
    required DeviceSnapshot? snapshot,
    required DeviceCapabilityProfile? profile,
    bool hasBenchmarkPassOnCurrentDevice = false,
  }) {
    final estMem = resolvedRuntimeMemoryBytes;
    if (snapshot != null && !isCompatibleWithAbis(snapshot.supportedAbis)) {
      return ModelCompatibilityEvaluation(
        status: ModelCompatibilityStatus.unsupportedArchitecture,
        reason:
            'Requires ${supportedAbis.join('/')} CPU; device supports ${snapshot.supportedAbis.join('/')}.',
        estimatedRuntimeBytes: estMem,
        canLoad: false,
      );
    }

    if (isImage &&
        snapshot != null &&
        snapshot.sdkInt > 0 &&
        !snapshot.supportsStableDiffusionArmFeatures) {
      return ModelCompatibilityEvaluation(
        status: ModelCompatibilityStatus.unsupportedArchitecture,
        reason:
            'Stable Diffusion ARM64 runtime requires Armv8.2 dot-product (asimddp) & fp16 (fphp).',
        estimatedRuntimeBytes: estMem,
        canLoad: false,
      );
    }

    if (profile != null && estMem > profile.safeInferenceMemoryBytes) {
      final reqGb = (estMem / (1024 * 1024 * 1024)).toStringAsFixed(2);
      final availGb = profile.safeInferenceMemoryGb.toStringAsFixed(2);
      return ModelCompatibilityEvaluation(
        status: ModelCompatibilityStatus.insufficientResources,
        reason:
            'Needs ~$reqGb GB working RAM, but only ~$availGb GB safe headroom is available right now.',
        estimatedRuntimeBytes: estMem,
        canLoad: false,
      );
    }

    if (snapshot != null &&
        snapshot.physicalRamGb + 0.35 < minRamGb) {
      return ModelCompatibilityEvaluation(
        status: ModelCompatibilityStatus.insufficientResources,
        reason: 'Requires at least $minRamGb GB physical RAM.',
        estimatedRuntimeBytes: estMem,
        canLoad: false,
      );
    }

    if (isExperimental ||
        architecture.toLowerCase().contains('flux') ||
        architecture.toLowerCase().contains('sdxl')) {
      return ModelCompatibilityEvaluation(
        status: ModelCompatibilityStatus.experimental,
        reason:
            'Heavy model family; expects long mobile generation latency and high memory load.',
        estimatedRuntimeBytes: estMem,
        canLoad: true,
      );
    }

    if (hasBenchmarkPassOnCurrentDevice) {
      return ModelCompatibilityEvaluation(
        status: ModelCompatibilityStatus.verifiedCompatible,
        reason: 'Verified via local benchmark pass on this device.',
        estimatedRuntimeBytes: estMem,
        canLoad: true,
      );
    }

    if (testedDeviceProfiles.isEmpty && architecture == 'unknown') {
      return ModelCompatibilityEvaluation(
        status: ModelCompatibilityStatus.notYetTested,
        reason:
            'Custom or unindexed model. Inspect GGUF/Safetensors header or run a short test.',
        estimatedRuntimeBytes: estMem,
        canLoad: true,
      );
    }

    return ModelCompatibilityEvaluation(
      status: ModelCompatibilityStatus.expectedCompatible,
      reason: 'Fits current memory & ABI profile; run local benchmark to verify.',
      estimatedRuntimeBytes: estMem,
      canLoad: true,
    );
  }
}
