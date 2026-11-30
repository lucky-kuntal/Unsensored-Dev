import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';

import 'llm_service.dart';

class EnhancedPromptResult {
  const EnhancedPromptResult({
    required this.positivePrompt,
    required this.negativePrompt,
    required this.sourceLabel,
    required this.usedLocalLlm,
  });

  final String positivePrompt;
  final String negativePrompt;
  final String sourceLabel;
  final bool usedLocalLlm;
}

/// Converts concise user ideas (English, Hindi, or Hinglish) into descriptive,
/// diffusion-ready positive and negative prompts locally.
///
/// Behavior honesty:
/// - If a local GGUF LLM is currently loaded in [LlmService], uses real LLM
///   generation to expand lighting, optics, palette, texture, and composition.
/// - Otherwise uses a transparent rule-based Hinglish/visual phrase expander so
///   the user always knows whether real LLM inference or rule-based expansion
///   produced the result.
class PromptAssistantService extends GetxService {
  static const _systemPrompt =
      'You rewrite rough user image ideas (including Hindi or Hinglish phrases) '
      'into one vivid, concise, English Stable Diffusion positive prompt and a clean '
      'negative prompt. Respond ONLY as compact JSON with keys '
      '"positive" and "negative". No markdown, no explanations, max 75 words.';

  Future<EnhancedPromptResult> enhancePrompt({
    required String rawInput,
    String styleHint = '',
    String? preferredModelPath,
  }) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Prompt cannot be empty.');
    }

    LlmService? llm;
    try {
      llm = Get.find<LlmService>();
    } catch (_) {}

    if (llm != null && llm.isLoaded.value && !llm.isGenerating.value) {
      try {
        final userQuery = StringBuffer()
          ..write('Idea: "$trimmed"')
          ..write(styleHint.isNotEmpty ? '\nStyle preference: $styleHint' : '')
          ..write('\nReturn {"positive":"...","negative":"..."}');

        final buffer = StringBuffer();
        await for (final token in llm.generate(
          messages: [
            {'role': 'user', 'content': userQuery.toString()},
          ],
          systemPrompt: _systemPrompt,
          temperature: 0.45,
          maxTokensOverride: 180,
        )) {
          buffer.write(token);
        }

        final parsed = _tryExtractPromptJson(buffer.toString());
        if (parsed != null && parsed.$1.isNotEmpty) {
          final modelPath = llm.loadedModelPath.value;
          final modelName = modelPath.isNotEmpty
              ? modelPath.split(RegExp(r'[/\\]')).last
              : 'Local LLM';
          return EnhancedPromptResult(
            positivePrompt: parsed.$1,
            negativePrompt: parsed.$2.isNotEmpty
                ? parsed.$2
                : _defaultNegativePrompt,
            sourceLabel: 'Expanded with Local LLM ($modelName)',
            usedLocalLlm: true,
          );
        }
      } catch (_) {
        // Fall through cleanly to deterministic expander if LLM JSON fails.
      }
    }

    return _deterministicExpand(trimmed, styleHint: styleHint);
  }

  static (String, String)? _tryExtractPromptJson(String raw) {
    try {
      final start = raw.indexOf('{');
      final end = raw.lastIndexOf('}');
      if (start == -1 || end <= start) return null;
      final decoded = jsonDecode(raw.substring(start, end + 1));
      if (decoded is Map<String, dynamic>) {
        final pos = (decoded['positive'] as String? ?? '').trim();
        final neg = (decoded['negative'] as String? ?? '').trim();
        if (pos.isNotEmpty) return (pos, neg);
      }
    } catch (_) {}
    return null;
  }

  static const _defaultNegativePrompt =
      'blurry, low quality, deformed hands, extra limbs, cropped frame, watermark, text, oversaturated artifacts';

  static EnhancedPromptResult _deterministicExpand(
    String raw, {
    String styleHint = '',
  }) {
    var translated = raw;
    // Map common Hindi/Hinglish visual cues cleanly into English prompt tags.
    const hinglishReplacements = <String, String>{
      'ladka': 'young man',
      'ladki': 'young woman',
      'aadmi': 'man',
      'aurat': 'woman',
      'barish': 'rainy evening with wet reflections',
      'baarish': 'rainy evening with wet reflections',
      'raat': 'nighttime atmosphere',
      'subah': 'golden morning sunlight',
      'shaam': 'warm sunset dusk',
      'shehar': 'urban city street',
      'pahad': 'dramatic mountain peaks',
      'samundar': 'ocean waves and coastal horizon',
      'jangal': 'lush misty forest',
      'gaadi': 'sleek sports car',
      'billi': 'cat',
      'kutta': 'dog',
      'sundar': 'detailed aesthetic',
      'khubsurat': 'photorealistic cinematic beauty',
      'purana': 'vintage weathered aesthetic',
      'bhavya': 'grand epic composition',
      'neela': 'deep cobalt blue lighting',
      'laal': 'crimson red accents',
    };

    hinglishReplacements.forEach((hi, en) {
      translated = translated.replaceAll(
        RegExp('\\b$hi\\b', caseSensitive: false),
        en,
      );
    });

    final modifiers = <String>[
      translated,
      if (styleHint.trim().isNotEmpty) styleHint.trim(),
      if (!translated.toLowerCase().contains('lighting'))
        'natural volumetric lighting',
      if (!translated.toLowerCase().contains('shot') &&
          !translated.toLowerCase().contains('lens'))
        '35mm editorial composition, sharp focus, rich texture depth',
    ];

    return EnhancedPromptResult(
      positivePrompt: modifiers.join(', '),
      negativePrompt: _defaultNegativePrompt,
      sourceLabel: 'Deterministic Hinglish + Style Expander (load a chat LLM for AI rewriting)',
      usedLocalLlm: false,
    );
  }
}
