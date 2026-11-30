import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;

import '../../models/ai_model_info.dart';
import '../../platform/native_diffusion_bridge.dart';

enum LoraTargetKind {
  diffusionSd15,
  diffusionSdxl,
  llmGguf,
  unknown,
}

class LoraAdapterEntry {
  const LoraAdapterEntry({
    required this.id,
    required this.name,
    required this.filePath,
    required this.fileSizeBytes,
    required this.sha256,
    required this.targetKind,
    required this.architectureHint,
    required this.weight,
    required this.enabled,
    required this.importedAt,
  });

  final String id;
  final String name;
  final String filePath;
  final int fileSizeBytes;
  final String sha256;
  final LoraTargetKind targetKind;
  final String architectureHint;
  final double weight;
  final bool enabled;
  final DateTime importedAt;

  bool get existsOnDisk => File(filePath).existsSync();

  String get targetLabel => switch (targetKind) {
        LoraTargetKind.diffusionSd15 => 'SD 1.5 / LCM LoRA',
        LoraTargetKind.diffusionSdxl => 'SDXL LoRA',
        LoraTargetKind.llmGguf => 'GGUF LLM Adapter',
        LoraTargetKind.unknown => 'Unclassified LoRA',
      };

  LoraAdapterEntry copyWith({double? weight, bool? enabled, String? name}) {
    return LoraAdapterEntry(
      id: id,
      name: name ?? this.name,
      filePath: filePath,
      fileSizeBytes: fileSizeBytes,
      sha256: sha256,
      targetKind: targetKind,
      architectureHint: architectureHint,
      weight: weight ?? this.weight,
      enabled: enabled ?? this.enabled,
      importedAt: importedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'filePath': filePath,
        'fileSizeBytes': fileSizeBytes,
        'sha256': sha256,
        'targetKind': targetKind.name,
        'architectureHint': architectureHint,
        'weight': weight,
        'enabled': enabled,
        'importedAt': importedAt.toIso8601String(),
      };

  factory LoraAdapterEntry.fromJson(Map<String, dynamic> json) {
    final kindRaw = json['targetKind'] as String? ?? 'unknown';
    final kind = LoraTargetKind.values.firstWhere(
      (k) => k.name == kindRaw,
      orElse: () => LoraTargetKind.unknown,
    );
    return LoraAdapterEntry(
      id: json['id'] as String? ?? p.basenameWithoutExtension(json['filePath'] as String? ?? 'lora'),
      name: json['name'] as String? ?? 'LoRA Adapter',
      filePath: json['filePath'] as String? ?? '',
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
      sha256: json['sha256'] as String? ?? '',
      targetKind: kind,
      architectureHint: json['architectureHint'] as String? ?? '',
      weight: ((json['weight'] as num?)?.toDouble() ?? 0.75).clamp(-2.0, 2.0),
      enabled: json['enabled'] == true,
      importedAt: DateTime.tryParse(json['importedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

/// Manages local LoRA adapters (`.safetensors` diffusion LoRAs and `.gguf`
/// language-model adapters), validates header compatibility against target
/// base checkpoints, and supplies verified active adapters to inference engines.
class LoraManagerService extends GetxService {
  static const _boxKey = 'lora_adapters_v1';

  final adapters = <LoraAdapterEntry>[].obs;

  Future<LoraManagerService> init() async {
    _loadFromBox();
    return this;
  }

  void _loadFromBox() {
    try {
      if (!Hive.isBoxOpen('models_meta')) return;
      final raw = Hive.box('models_meta').get(_boxKey);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        adapters.assignAll(
          decoded
              .whereType<Map<String, dynamic>>()
              .map(LoraAdapterEntry.fromJson),
        );
      }
    } catch (_) {}
  }

  void _saveToBox() {
    try {
      if (!Hive.isBoxOpen('models_meta')) return;
      Hive.box('models_meta').put(
        _boxKey,
        jsonEncode(adapters.map((a) => a.toJson()).toList()),
      );
    } catch (_) {}
  }

  /// Inspects a local `.safetensors` or `.gguf` LoRA file, computes its SHA-256
  /// fingerprint, classifies base architecture compatibility, and registers it.
  Future<LoraAdapterEntry> importLoraFile(
    String filePath, {
    double initialWeight = 0.75,
    bool autoEnable = true,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('LoRA file not found.', filePath);
    }
    final sizeBytes = await file.length();
    if (sizeBytes < 1024) {
      throw FormatException('File is too small (${sizeBytes}B) to be a valid LoRA adapter.');
    }

    final inspect = await _inspectLoraHeader(file);
    final digest = await sha256.bind(file.openRead()).first;

    final existingIdx = adapters.indexWhere((a) => a.filePath == filePath);
    final entry = LoraAdapterEntry(
      id: existingIdx >= 0
          ? adapters[existingIdx].id
          : 'lora_${DateTime.now().millisecondsSinceEpoch}',
      name: p.basenameWithoutExtension(filePath),
      filePath: filePath,
      fileSizeBytes: sizeBytes,
      sha256: digest.toString(),
      targetKind: inspect.$1,
      architectureHint: inspect.$2,
      weight: initialWeight.clamp(-2.0, 2.0),
      enabled: autoEnable,
      importedAt: DateTime.now(),
    );

    if (existingIdx >= 0) {
      adapters[existingIdx] = entry;
    } else {
      adapters.insert(0, entry);
    }
    _saveToBox();
    return entry;
  }

  void toggleAdapter(String id, bool enabled) {
    final idx = adapters.indexWhere((a) => a.id == id);
    if (idx < 0) return;
    adapters[idx] = adapters[idx].copyWith(enabled: enabled);
    _saveToBox();
  }

  void updateWeight(String id, double weight) {
    final idx = adapters.indexWhere((a) => a.id == id);
    if (idx < 0) return;
    adapters[idx] = adapters[idx].copyWith(weight: weight.clamp(-2.0, 2.0));
    _saveToBox();
  }

  void removeAdapter(String id) {
    adapters.removeWhere((a) => a.id == id);
    _saveToBox();
  }

  ({bool compatible, String? warning}) checkCompatibility(
    LoraAdapterEntry lora,
    AiModelInfo baseModel,
  ) {
    if (!lora.existsOnDisk) {
      return (compatible: false, warning: 'Adapter file missing on disk.');
    }
    if (baseModel.isLlm) {
      if (lora.targetKind != LoraTargetKind.llmGguf) {
        return (
          compatible: false,
          warning: 'Diffusion LoRAs cannot be attached to GGUF text LLMs.',
        );
      }
      return (compatible: true, warning: null);
    }

    if (lora.targetKind == LoraTargetKind.llmGguf) {
      return (
        compatible: false,
        warning: 'GGUF LLM adapters cannot run inside Stable Diffusion.',
      );
    }

    final arch = baseModel.architecture.toLowerCase();
    final isBaseSdxl = arch.contains('sdxl');
    if (lora.targetKind == LoraTargetKind.diffusionSdxl && !isBaseSdxl) {
      return (
        compatible: false,
        warning: 'SDXL LoRA is incompatible with ${baseModel.name} (${baseModel.architecture}).',
      );
    }
    if (lora.targetKind == LoraTargetKind.diffusionSd15 && isBaseSdxl) {
      return (
        compatible: false,
        warning: 'SD 1.5 LoRA is incompatible with SDXL checkpoint ${baseModel.name}.',
      );
    }
    return (compatible: true, warning: null);
  }

  List<NativeLoraSpec> activeDiffusionSpecsFor(AiModelInfo baseModel) {
    return [
      for (final a in adapters)
        if (a.enabled && checkCompatibility(a, baseModel).compatible)
          NativeLoraSpec(path: a.filePath, multiplier: a.weight),
    ];
  }

  static Future<(LoraTargetKind, String)> _inspectLoraHeader(File file) async {
    final raf = await file.open();
    try {
      final headerPrefix = await raf.read(8);
      if (headerPrefix.length >= 4 &&
          headerPrefix[0] == 0x47 &&
          headerPrefix[1] == 0x47 &&
          headerPrefix[2] == 0x55 &&
          headerPrefix[3] == 0x46) {
        return (LoraTargetKind.llmGguf, 'GGUF LoRA adapter');
      }

      if (headerPrefix.length >= 8) {
        final bd = ByteData.sublistView(headerPrefix);
        final headerLen = bd.getUint64(0, Endian.little);
        if (headerLen > 2 && headerLen < 8 * 1024 * 1024) {
          final readLen = headerLen.clamp(0, 512 * 1024);
          final jsonBytes = await raf.read(readLen);
          final sample = utf8.decode(jsonBytes, allowMalformed: true);
          if (sample.contains('lora_unet_down_blocks') ||
              sample.contains('lora_te1_') ||
              sample.contains('lora_te2_') ||
              sample.contains('conditioner.embedders')) {
            if (sample.contains('lora_te2_') ||
                sample.contains('conditioner.embedders')) {
              return (LoraTargetKind.diffusionSdxl, 'Safetensors SDXL LoRA');
            }
            return (LoraTargetKind.diffusionSd15, 'Safetensors SD 1.5 LoRA');
          }
          if (sample.contains('lora_te_') || sample.contains('lora_unet_')) {
            return (LoraTargetKind.diffusionSd15, 'Safetensors SD 1.5 LoRA');
          }
          if (sample.contains('lora_A') || sample.contains('lora_B')) {
            return (LoraTargetKind.diffusionSd15, 'PEFT / Kohya LoRA');
          }
        }
      }
      final ext = p.extension(file.path).toLowerCase();
      if (ext == '.gguf') {
        return (LoraTargetKind.llmGguf, 'GGUF Adapter');
      }
      return (LoraTargetKind.unknown, 'Safetensors Adapter ($ext)');
    } finally {
      await raf.close();
    }
  }
}
