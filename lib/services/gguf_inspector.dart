import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../models/ai_model_info.dart';

enum ModelFileContainer {
  gguf,
  safetensors,
  ckpt,
  unknown,
}

class GgufInspectionResult {
  final bool isValid;
  final String? error;
  final ModelFileContainer container;
  final int fileSizeBytes;
  final int version;
  final int tensorCount;
  final int kvCount;
  final String architecture;
  final String modelName;
  final String quantizationLabel;
  final int? fileType;
  final int? contextLength;
  final int? blockCount;
  final int? embeddingLength;
  final int? headCount;
  final int? headCountKv;
  final int? slidingWindow;
  final int? vocabSize;
  final bool hasChatTemplate;
  final ModelKind detectedKind;
  final String detectedRole;

  const GgufInspectionResult({
    required this.isValid,
    this.error,
    required this.container,
    required this.fileSizeBytes,
    this.version = 0,
    this.tensorCount = 0,
    this.kvCount = 0,
    this.architecture = 'unknown',
    this.modelName = '',
    this.quantizationLabel = 'unknown',
    this.fileType,
    this.contextLength,
    this.blockCount,
    this.embeddingLength,
    this.headCount,
    this.headCountKv,
    this.slidingWindow,
    this.vocabSize,
    this.hasChatTemplate = false,
    this.detectedKind = ModelKind.llm,
    this.detectedRole = 'checkpoint',
  });

  bool get isSupportedLlmArchitecture {
    final arch = architecture.toLowerCase();
    if (arch.isEmpty || arch == 'unknown') return false;
    const unsupportedDiffusion = {
      'sd',
      'sdxl',
      'flux',
      'sd3',
      'wan',
      'stable-diffusion',
    };
    return !unsupportedDiffusion.contains(arch) &&
        detectedKind == ModelKind.llm;
  }

  /// Estimates KV-cache bytes per token for `f16` given GQA metadata, or fallback heuristic.
  int estimateKvBytesPerToken({double bytesPerElement = 2.0}) {
    final layers = blockCount ?? 32;
    final heads = headCount ?? 32;
    final kvHeads = headCountKv ?? heads;
    final embd = embeddingLength ?? 2560;
    final headDim = (heads > 0) ? (embd ~/ heads) : 128;
    // K + V tensors: 2 * layers * kvHeads * headDim * bytesPerElement
    final perToken = (2 * layers * kvHeads * headDim * bytesPerElement).round();
    return perToken.clamp(8192, 4 * 1024 * 1024);
  }
}

class ModelFileInspector {
  static const int _maxHeaderReadBytes = 24 * 1024 * 1024;
  static const int _maxSafetensorsHeader = 64 * 1024 * 1024;

  static Future<GgufInspectionResult> inspectFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      return GgufInspectionResult(
        isValid: false,
        error: 'File does not exist.',
        container: ModelFileContainer.unknown,
        fileSizeBytes: 0,
      );
    }

    final size = await file.length();
    if (size < 32) {
      return GgufInspectionResult(
        isValid: false,
        error: 'File is truncated or empty ($size bytes).',
        container: ModelFileContainer.unknown,
        fileSizeBytes: size,
      );
    }

    final raf = await file.open();
    try {
      final magic = await raf.read(8);
      if (magic.length < 8) {
        return GgufInspectionResult(
          isValid: false,
          error: 'Could not read file header.',
          container: ModelFileContainer.unknown,
          fileSizeBytes: size,
        );
      }

      if (magic[0] == 0x47 &&
          magic[1] == 0x47 &&
          magic[2] == 0x55 &&
          magic[3] == 0x46) {
        return await _inspectGguf(raf, filePath, size);
      }

      // Check Safetensors header (uint64 LE length followed by JSON '{')
      final bd = ByteData.sublistView(Uint8List.fromList(magic));
      final stLen = bd.getUint64(0, Endian.little);
      if (stLen >= 2 &&
          stLen <= _maxSafetensorsHeader &&
          8 + stLen <= size) {
        final peek = await raf.read(1);
        if (peek.isNotEmpty && peek[0] == 0x7B) {
          await raf.setPosition(8);
          final jsonBytes = await raf.read(stLen);
          return _inspectSafetensors(jsonBytes, filePath, size);
        }
      }

      // Check PKZIP / PyTorch checkpoint magic (`PK\x03\x04` or pickle `\x80`)
      final ext = p.extension(filePath).toLowerCase();
      if ((ext == '.ckpt' || ext == '.pt' || ext == '.pth') &&
          size > 10 * 1024 * 1024) {
        return GgufInspectionResult(
          isValid: true,
          container: ModelFileContainer.ckpt,
          fileSizeBytes: size,
          architecture: 'sd-ckpt',
          modelName: p.basenameWithoutExtension(filePath),
          quantizationLabel: 'FP16/FP32',
          detectedKind: ModelKind.image,
          detectedRole: 'checkpoint',
        );
      }

      return GgufInspectionResult(
        isValid: false,
        error:
            'Unrecognized binary format. Expected GGUF or Safetensors header.',
        container: ModelFileContainer.unknown,
        fileSizeBytes: size,
      );
    } catch (e) {
      return GgufInspectionResult(
        isValid: false,
        error: 'Header inspection failed: $e',
        container: ModelFileContainer.unknown,
        fileSizeBytes: size,
      );
    } finally {
      await raf.close();
    }
  }

  static Future<GgufInspectionResult> _inspectGguf(
    RandomAccessFile raf,
    String filePath,
    int fileSize,
  ) async {
    await raf.setPosition(0);
    final reader = _BufferedFileReader(raf, fileSize);
    final magic = await reader.readUint32();
    if (magic != 0x46554747) {
      return GgufInspectionResult(
        isValid: false,
        error: 'Invalid GGUF magic header.',
        container: ModelFileContainer.gguf,
        fileSizeBytes: fileSize,
      );
    }

    final version = await reader.readUint32();
    if (version < 2 || version > 3) {
      return GgufInspectionResult(
        isValid: false,
        error: 'Unsupported GGUF version $version (expected v2 or v3).',
        container: ModelFileContainer.gguf,
        fileSizeBytes: fileSize,
        version: version,
      );
    }

    final tensorCount = await reader.readUint64();
    final kvCount = await reader.readUint64();
    if (tensorCount <= 0 || tensorCount > 131072 || kvCount > 65536) {
      return GgufInspectionResult(
        isValid: false,
        error:
            'Corrupt GGUF header (tensors=$tensorCount, kvCount=$kvCount).',
        container: ModelFileContainer.gguf,
        fileSizeBytes: fileSize,
        version: version,
      );
    }

    final meta = <String, Object?>{};
    final maxRead = kvCount > 256 ? 256 : kvCount;
    for (var i = 0; i < maxRead; i++) {
      if (reader.offset > _maxHeaderReadBytes) break;
      final key = await reader.readGgufString(maxLen: 4096);
      final vtype = await reader.readUint32();
      final val = await _readOrSkipValue(reader, key, vtype);
      if (val != null && _isInterestingKey(key)) {
        meta[key] = val;
      }
      if (key == 'tokenizer.ggml.tokens' && val is int) {
        meta['_vocab_size'] = val;
      }
    }

    final archRaw = (meta['general.architecture'] as String?)?.trim() ?? '';
    final arch = archRaw.isNotEmpty ? archRaw : _inferArchFromFilename(filePath);
    final modelName =
        (meta['general.name'] as String?)?.trim() ??
        p.basenameWithoutExtension(filePath);
    final fileType = meta['general.file_type'] as int?;
    final hasChatTemplate =
        (meta['tokenizer.chat_template'] as String?)?.isNotEmpty ?? false;

    int? readArchInt(String suffix) {
      final v = meta['$arch.$suffix'];
      if (v is int) return v;
      for (final entry in meta.entries) {
        if (entry.key.endsWith('.$suffix') && entry.value is int) {
          return entry.value as int;
        }
      }
      return null;
    }

    final lowerName = p.basename(filePath).toLowerCase();
    final lowerArch = arch.toLowerCase();
    final isDiffusion = lowerArch.contains('sd') ||
        lowerArch.contains('flux') ||
        lowerArch.contains('diffusion') ||
        lowerArch.contains('taesd') ||
        (lowerArch == 'unknown' &&
            (lowerName.contains('sdxs') ||
                lowerName.contains('sd-turbo') ||
                lowerName.contains('dreamshaper') ||
                lowerName.contains('taesd')));

    return GgufInspectionResult(
      isValid: true,
      container: ModelFileContainer.gguf,
      fileSizeBytes: fileSize,
      version: version,
      tensorCount: tensorCount,
      kvCount: kvCount,
      architecture: arch,
      modelName: modelName,
      quantizationLabel:
          _fileTypeToLabel(fileType) ?? _inferQuantFromFilename(filePath),
      fileType: fileType,
      contextLength: readArchInt('context_length'),
      blockCount: readArchInt('block_count'),
      embeddingLength: readArchInt('embedding_length'),
      headCount: readArchInt('attention.head_count'),
      headCountKv: readArchInt('attention.head_count_kv'),
      slidingWindow: readArchInt('attention.sliding_window'),
      vocabSize: meta['_vocab_size'] as int?,
      hasChatTemplate: hasChatTemplate,
      detectedKind: isDiffusion ? ModelKind.image : ModelKind.llm,
      detectedRole: lowerName.contains('taesd') ? 'taesd' : 'checkpoint',
    );
  }

  static GgufInspectionResult _inspectSafetensors(
    List<int> jsonBytes,
    String filePath,
    int fileSize,
  ) {
    final decoded = jsonDecode(utf8.decode(jsonBytes));
    if (decoded is! Map<String, dynamic>) {
      return GgufInspectionResult(
        isValid: false,
        error: 'Safetensors header is not a valid JSON map.',
        container: ModelFileContainer.safetensors,
        fileSizeBytes: fileSize,
      );
    }

    final keys = decoded.keys.where((k) => k != '__metadata__').toList();
    if (keys.isEmpty) {
      return GgufInspectionResult(
        isValid: false,
        error: 'Safetensors file contains no tensor definitions.',
        container: ModelFileContainer.safetensors,
        fileSizeBytes: fileSize,
      );
    }

    var hasDiffusion = false;
    var hasConditioner = false;
    var hasVae = false;
    for (final k in keys) {
      if (k.startsWith('model.diffusion_model.') ||
          k.startsWith('down_blocks.') ||
          k.startsWith('double_blocks.')) {
        hasDiffusion = true;
      } else if (k.startsWith('cond_stage_model.') ||
          k.startsWith('conditioner.')) {
        hasConditioner = true;
      } else if (k.startsWith('first_stage_model.') ||
          k.startsWith('decoder.')) {
        hasVae = true;
      }
    }

    final role = (hasDiffusion)
        ? (hasConditioner || hasVae ? 'checkpoint' : 'diffusion_model')
        : (hasVae ? 'vae' : (hasConditioner ? 'clip' : 'checkpoint'));

    final arch = keys.any((k) => k.contains('label_emb.0.0.weight'))
        ? 'sdxl'
        : keys.any((k) => k.contains('double_blocks.'))
            ? 'flux'
            : 'sd-1.x/2.x';

    return GgufInspectionResult(
      isValid: true,
      container: ModelFileContainer.safetensors,
      fileSizeBytes: fileSize,
      tensorCount: keys.length,
      architecture: arch,
      modelName: p.basenameWithoutExtension(filePath),
      quantizationLabel: _inferQuantFromFilename(filePath),
      detectedKind: ModelKind.image,
      detectedRole: role,
    );
  }

  static bool _isInterestingKey(String key) {
    if (key.startsWith('general.')) return true;
    if (key == 'tokenizer.chat_template') return true;
    return key.endsWith('.context_length') ||
        key.endsWith('.block_count') ||
        key.endsWith('.embedding_length') ||
        key.endsWith('.attention.head_count') ||
        key.endsWith('.attention.head_count_kv') ||
        key.endsWith('.attention.sliding_window');
  }

  static Future<Object?> _readOrSkipValue(
    _BufferedFileReader r,
    String key,
    int vtype, {
    int depth = 0,
  }) async {
    if (depth > 4) {
      throw const FormatException('Nested GGUF array depth exceeded');
    }
    switch (vtype) {
      case 0: // UINT8
      case 1: // INT8
        return r.readUint8();
      case 7: // BOOL
        return (await r.readUint8()) != 0;
      case 2: // UINT16
      case 3: // INT16
        return r.readUint16();
      case 4: // UINT32
        return r.readUint32();
      case 5: // INT32
        return r.readInt32();
      case 6: // FLOAT32
        return r.readFloat32();
      case 10: // UINT64
      case 11: // INT64
        return r.readUint64();
      case 12: // FLOAT64
        return r.readFloat64();
      case 8: // STRING
        if (_isInterestingKey(key)) {
          return r.readGgufString(maxLen: 262144);
        }
        final len = await r.readUint64();
        if (len < 0 || len > 16 * 1024 * 1024) {
          throw FormatException('Invalid GGUF string length $len');
        }
        await r.skip(len);
        return null;
      case 9: // ARRAY
        final elemType = await r.readUint32();
        final count = await r.readUint64();
        if (count < 0 || count > 1 << 23) {
          throw FormatException('Invalid GGUF array count $count');
        }
        final fixedSize = _fixedScalarSize(elemType);
        if (fixedSize != null) {
          await r.skip(fixedSize * count);
          return count;
        }
        for (var i = 0; i < count; i++) {
          await _readOrSkipValue(r, '', elemType, depth: depth + 1);
        }
        return count;
      default:
        throw FormatException('Unknown GGUF value type $vtype');
    }
  }

  static int? _fixedScalarSize(int vtype) => switch (vtype) {
        0 || 1 || 7 => 1,
        2 || 3 => 2,
        4 || 5 || 6 => 4,
        10 || 11 || 12 => 8,
        _ => null,
      };

  static String? _fileTypeToLabel(int? fileType) => switch (fileType) {
        0 => 'F32',
        1 => 'F16',
        2 => 'Q4_0',
        3 => 'Q4_1',
        7 => 'Q8_0',
        10 => 'Q2_K',
        11 => 'Q3_K_S',
        12 => 'Q3_K_M',
        13 => 'Q3_K_L',
        14 => 'Q4_K_S',
        15 => 'Q4_K_M',
        16 => 'Q5_K_S',
        17 => 'Q5_K_M',
        18 => 'Q6_K',
        19 => 'IQ2_XXS',
        20 => 'IQ2_XS',
        24 => 'IQ1_S',
        25 => 'IQ4_NL',
        26 => 'IQ3_S',
        28 => 'IQ4_XS',
        _ => null,
      };

  static String _inferArchFromFilename(String path) {
    final lower = p.basename(path).toLowerCase();
    if (lower.contains('gemma-3') || lower.contains('gemma3')) return 'gemma3';
    if (lower.contains('gemma-2') || lower.contains('gemma2')) return 'gemma2';
    if (lower.contains('qwen3.5') || lower.contains('qwen35')) return 'qwen35';
    if (lower.contains('qwen')) return 'qwen2';
    if (lower.contains('llama-3') || lower.contains('llama3')) return 'llama';
    if (lower.contains('mistral')) return 'mistral';
    if (lower.contains('deepseek')) return 'deepseek2';
    return 'unknown';
  }

  static String _inferQuantFromFilename(String path) {
    final upper = p.basename(path).toUpperCase();
    for (final q in const [
      'Q4_K_M',
      'Q4_K_S',
      'Q5_K_M',
      'Q5_1',
      'Q5_0',
      'Q6_K',
      'Q8_0',
      'Q4_0',
      'IQ4_XS',
      'Q3_K_M',
      'FP16',
      'F16',
    ]) {
      if (upper.contains(q)) return q;
    }
    return 'Auto';
  }
}

class _BufferedFileReader {
  final RandomAccessFile _raf;
  final int _fileSize;
  Uint8List _buf = Uint8List(0);
  int _bufStart = 0;
  int _pos = 0;

  static const int _chunkSize = 65536;

  _BufferedFileReader(this._raf, this._fileSize);

  int get offset => _pos;

  Future<void> _ensure(int bytesNeeded) async {
    if (_pos + bytesNeeded > _fileSize) {
      throw const FormatException('Unexpected EOF while reading GGUF header');
    }
    if (_pos >= _bufStart && _pos + bytesNeeded <= _bufStart + _buf.length) {
      return;
    }
    await _raf.setPosition(_pos);
    final toRead = (_fileSize - _pos).clamp(
      bytesNeeded,
      bytesNeeded > _chunkSize ? bytesNeeded : _chunkSize,
    );
    _buf = Uint8List.fromList(await _raf.read(toRead));
    _bufStart = _pos;
    if (_buf.length < bytesNeeded) {
      throw const FormatException('Short read while parsing GGUF header');
    }
  }

  int get _rel => _pos - _bufStart;

  Future<int> readUint8() async {
    await _ensure(1);
    final v = _buf[_rel];
    _pos += 1;
    return v;
  }

  Future<int> readUint16() async {
    await _ensure(2);
    final bd = ByteData.sublistView(_buf, _rel, _rel + 2);
    _pos += 2;
    return bd.getUint16(0, Endian.little);
  }

  Future<int> readUint32() async {
    await _ensure(4);
    final bd = ByteData.sublistView(_buf, _rel, _rel + 4);
    _pos += 4;
    return bd.getUint32(0, Endian.little);
  }

  Future<int> readInt32() async {
    await _ensure(4);
    final bd = ByteData.sublistView(_buf, _rel, _rel + 4);
    _pos += 4;
    return bd.getInt32(0, Endian.little);
  }

  Future<double> readFloat32() async {
    await _ensure(4);
    final bd = ByteData.sublistView(_buf, _rel, _rel + 4);
    _pos += 4;
    return bd.getFloat32(0, Endian.little);
  }

  Future<int> readUint64() async {
    await _ensure(8);
    final bd = ByteData.sublistView(_buf, _rel, _rel + 8);
    _pos += 8;
    return bd.getUint64(0, Endian.little);
  }

  Future<double> readFloat64() async {
    await _ensure(8);
    final bd = ByteData.sublistView(_buf, _rel, _rel + 8);
    _pos += 8;
    return bd.getFloat64(0, Endian.little);
  }

  Future<String> readGgufString({int maxLen = 65536}) async {
    final len = await readUint64();
    if (len < 0 || len > maxLen) {
      throw FormatException('GGUF string length $len exceeds max $maxLen');
    }
    if (len == 0) return '';
    await _ensure(len);
    final str = utf8.decode(_buf.sublist(_rel, _rel + len), allowMalformed: true);
    _pos += len;
    return str;
  }

  Future<void> skip(int bytes) async {
    if (bytes <= 0) return;
    if (_pos + bytes > _fileSize) {
      throw const FormatException('Skip past EOF in GGUF header');
    }
    _pos += bytes;
  }
}
