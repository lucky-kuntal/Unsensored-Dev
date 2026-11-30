import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:llamadart/llamadart.dart';
import 'package:path/path.dart' as p;
import 'package:portable_ai_flutter/models/ai_model_info.dart';
import 'package:portable_ai_flutter/services/image_generation_service.dart';
import 'package:portable_ai_flutter/services/model_manager.dart';

Uint8List _buildMinimalValidGguf({int totalLength = 4096}) {
  final bytes = Uint8List(totalLength);
  final bd = ByteData.sublistView(bytes);
  // "GGUF" LE magic = 0x46554747
  bd.setUint32(0, 0x46554747, Endian.little);
  // version = 3
  bd.setUint32(4, 3, Endian.little);
  // tensorCount = 1, kvCount = 0
  bd.setUint64(8, 1, Endian.little);
  bd.setUint64(16, 0, Endian.little);
  // Deterministic payload pattern for Range slice testing
  for (var i = 32; i < totalLength; i++) {
    bytes[i] = (i * 13 + 7) & 0xFF;
  }
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  HttpOverrides? prevOverrides;

  setUp(() {
    prevOverrides = HttpOverrides.current;
    // Allow real loopback HTTP sockets against local HttpServer in unit tests.
    HttpOverrides.global = null;
  });

  tearDown(() {
    HttpOverrides.global = prevOverrides;
    Get.reset();
  });

  group('ModelManager Resumable Downloads', () {
    test('preserves partial file across 302 redirect and completes via HTTP 206 Range', () async {
      final tempDir = await Directory.systemTemp.createTemp('mm_dl_resume_');
      addTearDown(() => tempDir.delete(recursive: true));

      final payload = _buildMinimalValidGguf(totalLength: 4096);
      final expectedSha = sha256.convert(payload).toString();

      var sawRedirectedRangeHeader = false;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/resolve/model.gguf') {
          req.response.statusCode = HttpStatus.movedTemporarily;
          req.response.headers.set(
            'location',
            'http://127.0.0.1:${server.port}/cdn/model.gguf',
          );
          await req.response.close();
          return;
        }

        if (req.uri.path == '/cdn/model.gguf') {
          final range = req.headers.value('range');
          if (range != null && range.startsWith('bytes=')) {
            sawRedirectedRangeHeader = true;
            final start = int.parse(range.substring(6, range.indexOf('-')));
            final slice = payload.sublist(start);
            req.response.statusCode = HttpStatus.partialContent;
            req.response.headers.set(
              'content-range',
              'bytes $start-${payload.length - 1}/${payload.length}',
            );
            req.response.contentLength = slice.length;
            req.response.add(slice);
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.ok;
          req.response.contentLength = payload.length;
          req.response.add(payload);
          await req.response.close();
        }
      });

      final manager = ModelManager();
      await manager.init(overrideModelsDir: tempDir.path);

      final model = AiModelInfo(
        id: 'test-resume',
        name: 'Test Resume Model',
        filename: 'test_resume.gguf',
        url: 'http://127.0.0.1:${server.port}/resolve/model.gguf',
        sizeGb: 0.001,
        downloadSizeBytes: payload.length,
        minRamGb: 4,
        label: 'STANDARD',
        badge: 'TEST',
        systemPrompt: '',
        sha256: expectedSha,
      );

      // Seed 95% of file in .part to simulate nearly-finished download before drop
      final splitAt = payload.length - 200;
      final partFile = File('${manager.getModelPath(model)}.part');
      await partFile.writeAsBytes(payload.sublist(0, splitAt), flush: true);

      await manager.downloadModel(model);

      expect(sawRedirectedRangeHeader, isTrue);
      expect(File(manager.getModelPath(model)).existsSync(), isTrue);
      expect(partFile.existsSync(), isFalse);
      expect(
        await File(manager.getModelPath(model)).readAsBytes(),
        equals(payload),
      );
      expect(manager.verifiedChecksums[model.filename], expectedSha);
    });

    test('does not delete complete .part file on HTTP 416 and verifies in background', () async {
      final tempDir = await Directory.systemTemp.createTemp('mm_dl_416_');
      addTearDown(() => tempDir.delete(recursive: true));

      final payload = _buildMinimalValidGguf(totalLength: 4096);
      final expectedSha = sha256.convert(payload).toString();

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        req.response.headers.set('content-range', 'bytes */${payload.length}');
        await req.response.close();
      });

      final manager = ModelManager();
      await manager.init(overrideModelsDir: tempDir.path);

      // Force network hit by leaving downloadSizeBytes = 0 (like custom/unknown size)
      // so HTTP 416 path is exercised end-to-end.
      final model = AiModelInfo(
        id: 'test-416',
        name: 'Test 416 Model',
        filename: 'test_416.gguf',
        url: 'http://127.0.0.1:${server.port}/model.gguf',
        sizeGb: 0.001,
        downloadSizeBytes: 0,
        minRamGb: 4,
        label: 'STANDARD',
        badge: 'TEST',
        systemPrompt: '',
        sha256: expectedSha,
      );

      final partFile = File('${manager.getModelPath(model)}.part');
      await partFile.writeAsBytes(payload, flush: true);

      await manager.downloadModel(model);

      expect(File(manager.getModelPath(model)).existsSync(), isTrue);
      expect(partFile.existsSync(), isFalse);
      expect(manager.verifiedChecksums[model.filename], expectedSha);
    });

    test('resolves optimal diffusion samplers cleanly per architecture', () {
      AiModelInfo stub(String arch) => AiModelInfo(
            id: 'm-$arch',
            name: arch,
            filename: 'm.safetensors',
            url: 'https://huggingface.co/test/m.safetensors',
            sizeGb: 1.5,
            minRamGb: 6,
            label: 'IMAGE',
            badge: 'TEST',
            systemPrompt: '',
            kind: ModelKind.image,
            architecture: arch,
            sha256: utf8
                .encode(arch)
                .map((b) => b.toRadixString(16).padLeft(2, '0'))
                .join()
                .padRight(64, '0'),
          );

      final sd15 = ImageGenerationService.resolveSamplingPreset(stub('sd-1.5'));
      expect(sd15.sampler, ImageGenerationSampler.dpmpp2m);
      expect(sd15.scheduler, ImageGenerationScheduler.karras);

      final lcm =
          ImageGenerationService.resolveSamplingPreset(stub('sd-1.5-lcm'));
      expect(lcm.sampler, ImageGenerationSampler.lcm);

      final sdxs = ImageGenerationService.resolveSamplingPreset(stub('sdxs'));
      expect(sdxs.sampler, ImageGenerationSampler.euler);
      expect(sdxs.scheduler, ImageGenerationScheduler.discrete);

      final sdxl = ImageGenerationService.resolveSamplingPreset(stub('sdxl'));
      expect(sdxl.sampler, ImageGenerationSampler.euler);
      expect(sdxl.scheduler, ImageGenerationScheduler.sgmUniform);

      expect(p.basename('test/m'), 'm');
    });
  });
}
