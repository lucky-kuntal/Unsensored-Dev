import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../studio/lora_manager_service.dart';
import '../../services/log_service.dart';

class DatasetImageItem {
  const DatasetImageItem({
    required this.id,
    required this.imagePath,
    required this.caption,
    required this.width,
    required this.height,
    required this.sha256,
  });

  final String id;
  final String imagePath;
  final String caption;
  final int width;
  final int height;
  final String sha256;

  DatasetImageItem copyWith({String? caption}) => DatasetImageItem(
        id: id,
        imagePath: imagePath,
        caption: caption ?? this.caption,
        width: width,
        height: height,
        sha256: sha256,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'imagePath': imagePath,
        'caption': caption,
        'width': width,
        'height': height,
        'sha256': sha256,
      };
}

class TrainerPreflightReport {
  const TrainerPreflightReport({
    required this.supportedOnPlatform,
    required this.pythonFound,
    required this.pythonVersion,
    required this.torchVersion,
    required this.cudaAvailable,
    required this.gpuName,
    required this.vramTotalMb,
    required this.vramFreeMb,
    required this.missingPackages,
    required this.readyForTraining,
    required this.advisory,
  });

  final bool supportedOnPlatform;
  final bool pythonFound;
  final String pythonVersion;
  final String? torchVersion;
  final bool cudaAvailable;
  final String? gpuName;
  final int vramTotalMb;
  final int vramFreeMb;
  final List<String> missingPackages;
  final bool readyForTraining;
  final String advisory;
}

/// Manages local dataset preparation, deduplication, captioning, ownership
/// attestation, and isolated Windows CUDA PyTorch LoRA worker execution.
///
/// Android honest capability model:
/// Local backward-pass LoRA diffusion training is blocked natively on Android
/// due to OS memory limits and thermal constraints, while full dataset prep,
/// SHA-256 deduplication, ZIP export, and caption editing work natively on
/// both Android and Windows.
class TrainingService extends GetxService {
  final datasetItems = <DatasetImageItem>[].obs;
  final consentAttested = false.obs;
  final preflight = Rxn<TrainerPreflightReport>();
  final isRunningPreflight = false.obs;
  final isTraining = false.obs;
  final currentStep = 0.obs;
  final totalSteps = 200.obs;
  final currentLoss = 0.0.obs;
  final peakVramMb = 0.obs;
  final etaSeconds = 0.obs;
  final statusMessage = 'Idle — configure dataset & run preflight'.obs;
  final trainingLogs = <String>[].obs;
  final lastExportedLoraPath = ''.obs;

  Process? _activeProcess;
  String? _activeRunOutputDir;

  Future<TrainingService> init() async {
    return this;
  }

  /// Resolves Python executable cleanly without shell invocation.
  Future<String?> _findPythonExecutable() async {
    if (Platform.isAndroid || Platform.isIOS) return null;
    for (final candidate in const ['python', 'python3', 'py']) {
      try {
        final res = await Process.run(candidate, ['--version']);
        if (res.exitCode == 0) return candidate;
      } catch (_) {}
    }
    return null;
  }

  String _resolveWorkerScriptPath() {
    final candidates = [
      p.join(Directory.current.path, 'scripts', 'lora_trainer', 'worker.py'),
      p.join(
        File(Platform.resolvedExecutable).parent.path,
        'scripts',
        'lora_trainer',
        'worker.py',
      ),
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return candidates.first;
  }

  /// Runs real environment preflight via `worker.py --mode preflight`.
  Future<TrainerPreflightReport> runPreflightCheck() async {
    isRunningPreflight.value = true;
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        const mobileReport = TrainerPreflightReport(
          supportedOnPlatform: false,
          pythonFound: false,
          pythonVersion: 'N/A',
          torchVersion: null,
          cudaAvailable: false,
          gpuName: null,
          vramTotalMb: 0,
          vramFreeMb: 0,
          missingPackages: ['Desktop Windows/Linux CUDA host required'],
          readyForTraining: false,
          advisory:
              'On-device PyTorch LoRA backpropagation is blocked on mobile ARM64 due to memory/thermal limits. Prepare, deduplicate, caption, and export your dataset bundle here, then train on Windows CUDA desktop.',
        );
        preflight.value = mobileReport;
        return mobileReport;
      }

      final pythonExe = await _findPythonExecutable();
      if (pythonExe == null) {
        const report = TrainerPreflightReport(
          supportedOnPlatform: true,
          pythonFound: false,
          pythonVersion: 'Not Found',
          torchVersion: null,
          cudaAvailable: false,
          gpuName: null,
          vramTotalMb: 0,
          vramFreeMb: 0,
          missingPackages: ['python 3.10+'],
          readyForTraining: false,
          advisory: 'Install Python 3.10+ on Windows PATH and retry preflight.',
        );
        preflight.value = report;
        return report;
      }

      final workerPath = _resolveWorkerScriptPath();
      if (!File(workerPath).existsSync()) {
        final report = TrainerPreflightReport(
          supportedOnPlatform: true,
          pythonFound: true,
          pythonVersion: 'Detected',
          torchVersion: null,
          cudaAvailable: false,
          gpuName: null,
          vramTotalMb: 0,
          vramFreeMb: 0,
          missingPackages: const ['scripts/lora_trainer/worker.py'],
          readyForTraining: false,
          advisory: 'Worker script missing at $workerPath.',
        );
        preflight.value = report;
        return report;
      }

      final proc = await Process.run(pythonExe, [workerPath, '--mode', 'preflight']);
      final lines = proc.stdout.toString().trim().split(RegExp(r'\r?\n'));
      final parsed = jsonDecode(lines.last) as Map<String, dynamic>;
      final missing = (parsed['missingPackages'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false);

      final report = TrainerPreflightReport(
        supportedOnPlatform: true,
        pythonFound: true,
        pythonVersion: parsed['pythonVersion'] as String? ?? 'Unknown',
        torchVersion: parsed['torchVersion'] as String?,
        cudaAvailable: parsed['cudaAvailable'] == true,
        gpuName: parsed['gpuName'] as String?,
        vramTotalMb: (parsed['vramTotalMb'] as num?)?.toInt() ?? 0,
        vramFreeMb: (parsed['vramFreeMb'] as num?)?.toInt() ?? 0,
        missingPackages: missing,
        readyForTraining: parsed['readyForTraining'] == true,
        advisory: parsed['installHint'] as String? ?? '',
      );
      preflight.value = report;
      return report;
    } catch (e) {
      final report = TrainerPreflightReport(
        supportedOnPlatform: !Platform.isAndroid,
        pythonFound: false,
        pythonVersion: 'Error',
        torchVersion: null,
        cudaAvailable: false,
        gpuName: null,
        vramTotalMb: 0,
        vramFreeMb: 0,
        missingPackages: const ['preflight_error'],
        readyForTraining: false,
        advisory: 'Preflight failed: $e',
      );
      preflight.value = report;
      return report;
    } finally {
      isRunningPreflight.value = false;
    }
  }

  /// Imports user-selected local images, validates resolution, checks SHA-256
  /// hashes to reject exact duplicates, and initializes paired captions.
  Future<({int added, int duplicatesSkipped, int invalidSkipped})> importImages(
    List<String> paths, {
    String triggerWord = 'undev_style',
  }) async {
    var added = 0;
    var dupes = 0;
    var invalid = 0;
    final seenHashes = {for (final d in datasetItems) d.sha256};

    for (final filePath in paths) {
      final f = File(filePath);
      if (!await f.exists()) {
        invalid++;
        continue;
      }
      final bytes = await f.readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null || decoded.width < 128 || decoded.height < 128) {
        invalid++;
        continue;
      }
      final digest = sha256.convert(bytes).toString();
      if (seenHashes.contains(digest)) {
        dupes++;
        continue;
      }
      seenHashes.add(digest);

      // Load sibling `.txt` caption if present alongside dataset image.
      final txtPath = '${p.withoutExtension(filePath)}.txt';
      var caption = '$triggerWord, ${p.basenameWithoutExtension(filePath).replaceAll('_', ' ')}';
      if (await File(txtPath).exists()) {
        final rawTxt = (await File(txtPath).readAsString()).trim();
        if (rawTxt.isNotEmpty) caption = rawTxt;
      }

      datasetItems.add(
        DatasetImageItem(
          id: 'ds_${DateTime.now().microsecondsSinceEpoch}',
          imagePath: filePath,
          caption: caption,
          width: decoded.width,
          height: decoded.height,
          sha256: digest,
        ),
      );
      added++;
    }

    return (added: added, duplicatesSkipped: dupes, invalidSkipped: invalid);
  }

  void updateCaption(String id, String caption) {
    final idx = datasetItems.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    datasetItems[idx] = datasetItems[idx].copyWith(caption: caption);
  }

  void removeItem(String id) {
    datasetItems.removeWhere((e) => e.id == id);
  }

  void clearDataset() {
    datasetItems.clear();
  }

  /// Packages the verified dataset + captions + training config JSON into a
  /// clean `.zip` bundle (usable on Android to transfer to Windows CUDA host).
  Future<String> exportDatasetBundle({
    String runName = 'undev_lora',
    int rank = 8,
    int steps = 200,
    double learningRate = 1e-4,
  }) async {
    if (datasetItems.isEmpty) {
      throw StateError('Dataset is empty.');
    }
    if (!consentAttested.value) {
      throw StateError(
        'Confirm rights & subject consent before exporting training dataset.',
      );
    }

    final archive = Archive();
    final manifestItems = <Map<String, dynamic>>[];

    for (var i = 0; i < datasetItems.length; i++) {
      final item = datasetItems[i];
      final ext = p.extension(item.imagePath);
      final name = 'img_${i.toString().padLeft(3, '0')}$ext';
      final bytes = await File(item.imagePath).readAsBytes();
      archive.addFile(ArchiveFile(name, bytes.length, bytes));

      final capBytes = utf8.encode(item.caption);
      final capName = 'img_${i.toString().padLeft(3, '0')}.txt';
      archive.addFile(ArchiveFile(capName, capBytes.length, capBytes));
      manifestItems.add({
        'file': name,
        'caption': item.caption,
        'sha256': item.sha256,
        'width': item.width,
        'height': item.height,
      });
    }

    final metaBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert({
        'runName': runName,
        'rank': rank,
        'steps': steps,
        'learningRate': learningRate,
        'consentAttested': true,
        'items': manifestItems,
      }),
    );
    archive.addFile(ArchiveFile('manifest.json', metaBytes.length, metaBytes));

    final zipData = ZipEncoder().encode(archive);
    final docsDir = await getApplicationDocumentsDirectory();
    final outDir = Directory(p.join(docsDir.path, 'unsensored_dev', 'datasets'));
    await outDir.create(recursive: true);
    final zipPath = p.join(
      outDir.path,
      '${runName}_${DateTime.now().millisecondsSinceEpoch}.zip',
    );
    await File(zipPath).writeAsBytes(zipData, flush: true);
    return zipPath;
  }

  /// Launches real PyTorch/PEFT/Diffusers LoRA training inside an isolated
  /// Python CUDA subprocess on desktop Windows/Linux.
  Future<void> startTraining({
    required String runName,
    String? baseModelPathOrRepo,
    int rank = 8,
    int steps = 200,
    double learningRate = 1e-4,
    int gradAccum = 4,
    int saveEvery = 100,
  }) async {
    if (isTraining.value) {
      throw StateError('A training run is already active.');
    }
    if (!consentAttested.value) {
      throw StateError('Ownership & consent attestation must be checked first.');
    }
    if (datasetItems.length < 4) {
      throw StateError('At least 4 valid images are required for LoRA training.');
    }

    final report = preflight.value ?? await runPreflightCheck();
    if (!report.readyForTraining) {
      throw StateError(
        'Training environment incomplete: ${report.advisory}',
      );
    }
    final pythonExe = await _findPythonExecutable();
    if (pythonExe == null) {
      throw StateError('Python executable unavailable.');
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final runDir = Directory(
      p.join(
        docsDir.path,
        'unsensored_dev',
        'training_runs',
        '${runName}_${DateTime.now().millisecondsSinceEpoch}',
      ),
    );
    await runDir.create(recursive: true);
    _activeRunOutputDir = runDir.path;

    final configPath = p.join(runDir.path, 'train_config.json');
    await File(configPath).writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'runName': runName,
        'baseModelPathOrRepo': baseModelPathOrRepo,
        'outputDir': runDir.path,
        'rank': rank,
        'steps': steps,
        'learningRate': learningRate,
        'gradAccum': gradAccum,
        'saveEvery': saveEvery,
        'resolution': 512,
        'consentAttested': true,
        'items': [
          for (final item in datasetItems)
            {'imagePath': item.imagePath, 'caption': item.caption},
        ],
      }),
    );

    isTraining.value = true;
    currentStep.value = 0;
    totalSteps.value = steps;
    currentLoss.value = 0.0;
    peakVramMb.value = 0;
    etaSeconds.value = 0;
    trainingLogs.clear();
    lastExportedLoraPath.value = '';
    statusMessage.value = 'Launching isolated PyTorch CUDA worker...';

    final workerPath = _resolveWorkerScriptPath();
    final proc = await Process.start(pythonExe, [
      workerPath,
      '--mode',
      'train',
      '--config',
      configPath,
    ]);
    _activeProcess = proc;

    proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) async {
      trainingLogs.add(line);
      if (trainingLogs.length > 150) {
        trainingLogs.removeAt(0);
      }
      try {
        final ev = jsonDecode(line) as Map<String, dynamic>;
        final type = ev['type'] as String? ?? '';
        switch (type) {
          case 'status':
            statusMessage.value = ev['message'] as String? ?? '';
          case 'step':
            currentStep.value = (ev['step'] as num?)?.toInt() ?? 0;
            totalSteps.value = (ev['totalSteps'] as num?)?.toInt() ?? steps;
            currentLoss.value = (ev['loss'] as num?)?.toDouble() ?? 0.0;
            peakVramMb.value = (ev['vramMb'] as num?)?.toInt() ?? 0;
            etaSeconds.value = (ev['etaSec'] as num?)?.toInt() ?? 0;
            statusMessage.value =
                'Step ${currentStep.value}/${totalSteps.value} · Loss ${currentLoss.value.toStringAsFixed(4)}';
          case 'complete':
            final outPath = ev['outputPath'] as String? ?? '';
            lastExportedLoraPath.value = outPath;
            statusMessage.value = 'Completed -> ${p.basename(outPath)}';
            if (outPath.isNotEmpty && File(outPath).existsSync()) {
              try {
                await Get.find<LoraManagerService>().importLoraFile(
                  outPath,
                  initialWeight: 0.8,
                  autoEnable: true,
                );
              } catch (_) {}
            }
          case 'error':
            statusMessage.value = 'Error: ${ev['message']}';
          case 'cancelled':
            statusMessage.value = 'Training cancelled cleanly.';
        }
      } catch (_) {}
    });

    proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((errLine) {
      trainingLogs.add('[stderr] $errLine');
      try {
        Get.find<LogService>().warn(errLine, source: 'Trainer');
      } catch (_) {}
    });

    final exitCode = await proc.exitCode;
    _activeProcess = null;
    isTraining.value = false;
    if (exitCode != 0 && lastExportedLoraPath.value.isEmpty) {
      if (!statusMessage.value.startsWith('Error:')) {
        statusMessage.value = 'Trainer exited with code $exitCode';
      }
    }
  }

  Future<void> cancelTraining() async {
    if (_activeRunOutputDir != null) {
      try {
        await File(p.join(_activeRunOutputDir!, '.stop')).writeAsString('1');
      } catch (_) {}
    }
    try {
      _activeProcess?.kill();
    } catch (_) {}
    statusMessage.value = 'Stopping training worker...';
  }
}
