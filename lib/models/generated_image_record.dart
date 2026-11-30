class GeneratedImageRecord {
  final String id;
  final String filePath;
  final String prompt;
  final String negativePrompt;
  final String modelId;
  final String modelName;
  final String backendName;
  final int seed;
  final int steps;
  final double cfgScale;
  final int width;
  final int height;
  final int elapsedMs;
  final DateTime createdAt;
  final String mode; // text_to_image | image_to_image | enhance
  final String? sourceImagePath;
  final double? denoiseStrength;
  final String? aspectPresetId;
  final List<String> activeLoras;
  final Map<String, int> stageTimingsMs;

  const GeneratedImageRecord({
    required this.id,
    required this.filePath,
    required this.prompt,
    required this.negativePrompt,
    required this.modelId,
    required this.modelName,
    required this.backendName,
    required this.seed,
    required this.steps,
    required this.cfgScale,
    required this.width,
    required this.height,
    required this.elapsedMs,
    required this.createdAt,
    this.mode = 'text_to_image',
    this.sourceImagePath,
    this.denoiseStrength,
    this.aspectPresetId,
    this.activeLoras = const [],
    this.stageTimingsMs = const {},
  });

  factory GeneratedImageRecord.fromJson(Map<String, dynamic> json) {
    final rawStages = json['stageTimingsMs'];
    final stages = <String, int>{};
    if (rawStages is Map) {
      for (final e in rawStages.entries) {
        stages[e.key.toString()] = (e.value as num?)?.toInt() ?? 0;
      }
    }
    return GeneratedImageRecord(
      id: json['id'] as String,
      filePath: json['filePath'] as String,
      prompt: json['prompt'] as String? ?? '',
      negativePrompt: json['negativePrompt'] as String? ?? '',
      modelId: json['modelId'] as String? ?? '',
      modelName: json['modelName'] as String? ?? '',
      backendName: json['backendName'] as String? ?? 'CPU',
      seed: (json['seed'] as num?)?.toInt() ?? 0,
      steps: (json['steps'] as num?)?.toInt() ?? 4,
      cfgScale: (json['cfgScale'] as num?)?.toDouble() ?? 1.0,
      width: (json['width'] as num?)?.toInt() ?? 512,
      height: (json['height'] as num?)?.toInt() ?? 512,
      elapsedMs: (json['elapsedMs'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      mode: json['mode'] as String? ?? 'text_to_image',
      sourceImagePath: json['sourceImagePath'] as String?,
      denoiseStrength: (json['denoiseStrength'] as num?)?.toDouble(),
      aspectPresetId: json['aspectPresetId'] as String?,
      activeLoras: (json['activeLoras'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      stageTimingsMs: stages,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'filePath': filePath,
        'prompt': prompt,
        'negativePrompt': negativePrompt,
        'modelId': modelId,
        'modelName': modelName,
        'backendName': backendName,
        'seed': seed,
        'steps': steps,
        'cfgScale': cfgScale,
        'width': width,
        'height': height,
        'elapsedMs': elapsedMs,
        'createdAt': createdAt.toIso8601String(),
        'mode': mode,
        if (sourceImagePath != null) 'sourceImagePath': sourceImagePath,
        if (denoiseStrength != null) 'denoiseStrength': denoiseStrength,
        if (aspectPresetId != null) 'aspectPresetId': aspectPresetId,
        if (activeLoras.isNotEmpty) 'activeLoras': activeLoras,
        if (stageTimingsMs.isNotEmpty) 'stageTimingsMs': stageTimingsMs,
      };
}
