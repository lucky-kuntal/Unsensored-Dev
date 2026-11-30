import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:portable_ai_flutter/features/studio/lora_manager_service.dart';
import 'package:portable_ai_flutter/features/training/training_service.dart';
import 'package:portable_ai_flutter/models/ai_model_info.dart';

void main() {
  test('TrainingService executes genuine Python preflight cleanly without simulating CUDA', () async {
    final svc = TrainingService();
    final report = await svc.runPreflightCheck();
    // On this Windows dev box Python is installed without torch -> readyForTraining must be false honestly!
    expect(report.supportedOnPlatform, !Platform.isAndroid);
    if (report.pythonFound) {
      expect(report.pythonVersion, isNotEmpty);
    }
    // ignore: avoid_print
    print(
      'TrainerPreflight python=${report.pythonFound}(${report.pythonVersion}) '
      'cuda=${report.cudaAvailable} missing=${report.missingPackages} '
      'ready=${report.readyForTraining}',
    );
  });

  test('TrainingService deduplicates exact SHA-256 dataset images and requires ownership attestation before training', () async {
    final tmp = await Directory.systemTemp.createTemp('undev_train_ds_');
    try {
      final image = img.Image(width: 256, height: 256);
      for (var y = 0; y < 256; y++) {
        for (var x = 0; x < 256; x++) {
          image.setPixelRgb(x, y, x, y, 128);
        }
      }
      final png = img.encodePng(image);
      final p1 = p.join(tmp.path, 'img_a.png');
      final p2 = p.join(tmp.path, 'img_b_dupe.png');
      await File(p1).writeAsBytes(png);
      await File(p2).writeAsBytes(png); // Identical bytes -> same SHA-256

      final svc = TrainingService();
      final res = await svc.importImages([p1, p2], triggerWord: 'my_style');
      expect(res.added, 1);
      expect(res.duplicatesSkipped, 1);
      expect(svc.datasetItems.first.caption, contains('my_style'));

      // Consent must block unattested training cleanly.
      await expectLater(
        svc.startTraining(runName: 'blocked_run'),
        throwsStateError,
      );
    } finally {
      await tmp.delete(recursive: true);
    }
  });

  test('LoraManagerService inspects Safetensors LoRA headers and validates architecture match', () async {
    final tmp = await Directory.systemTemp.createTemp('undev_lora_test_');
    try {
      final headerJson = jsonEncode({
        'lora_unet_down_blocks_0_attentions_0_transformer_blocks_0_attn1_to_q.lora_down.weight': {
          'dtype': 'F16',
          'shape': [8, 320],
          'data_offsets': [0, 5120],
        },
      });
      final headerBytes = utf8.encode(headerJson);
      final bd = ByteData(8)..setUint64(0, headerBytes.length, Endian.little);
      final loraFile = File(p.join(tmp.path, 'neon_style.safetensors'));
      final raf = await loraFile.open(mode: FileMode.write);
      await raf.writeFrom(bd.buffer.asUint8List());
      await raf.writeFrom(headerBytes);
      await raf.writeFrom(Uint8List(2048));
      await raf.close();

      final mgr = LoraManagerService();
      final entry = await mgr.importLoraFile(loraFile.path, initialWeight: 0.8);
      expect(entry.targetKind, LoraTargetKind.diffusionSd15);
      expect(entry.enabled, isTrue);

      const sd15Model = AiModelInfo(
        id: 'sd15',
        name: 'LCM DreamShaper',
        filename: 'lcm.gguf',
        url: '',
        sizeGb: 1.5,
        minRamGb: 6,
        label: 'IMAGE',
        badge: '',
        systemPrompt: '',
        kind: ModelKind.image,
        architecture: 'sd-1.5-lcm',
      );
      const sdxlModel = AiModelInfo(
        id: 'sdxl',
        name: 'SDXL Lightning',
        filename: 'sdxl.gguf',
        url: '',
        sizeGb: 4.0,
        minRamGb: 8,
        label: 'IMAGE',
        badge: '',
        systemPrompt: '',
        kind: ModelKind.image,
        architecture: 'sdxl-lightning',
      );

      expect(mgr.checkCompatibility(entry, sd15Model).compatible, isTrue);
      expect(mgr.checkCompatibility(entry, sdxlModel).compatible, isFalse);
    } finally {
      await tmp.delete(recursive: true);
    }
  });
}
