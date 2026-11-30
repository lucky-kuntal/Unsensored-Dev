import 'package:flutter_test/flutter_test.dart';
import 'package:portable_ai_flutter/features/chat/streaming_text_controller.dart';
import 'package:portable_ai_flutter/services/llm_service.dart';
import 'package:portable_ai_flutter/services/prompt_assistant_service.dart';

void main() {
  test('StreamingTextController keeps Hindi graphemes and emojis intact across buffered frames', () async {
    final ctrl = StreamingTextController(
      flushInterval: const Duration(milliseconds: 10),
      maxGraphemesPerFrame: 4,
    );
    ctrl.start();
    const hindiAndEmoji = 'नमस्ते दोस्तों! 🚀✨ अब हम लोकल एआई चला रहे हैं।';
    // Feed in fragmented chunks simulating streaming decoder splits.
    for (var i = 0; i < hindiAndEmoji.length; i += 2) {
      final end = (i + 2).clamp(0, hindiAndEmoji.length);
      ctrl.appendChunk(hindiAndEmoji.substring(i, end));
    }

    await Future.delayed(const Duration(milliseconds: 220));
    ctrl.complete();

    expect(ctrl.displayedText, hindiAndEmoji);
    expect(ctrl.isStreaming, isFalse);
    expect(ctrl.isCompleted, isTrue);
    ctrl.dispose();
  });

  test('StreamingTextController splits completed Markdown paragraphs and code fences', () {
    final ctrl = StreamingTextController();
    ctrl.start();
    ctrl.syncRawText(
      'First paragraph done.\n\n```dart\nvoid main() {}\n```\n\nTrailing draft typing',
    );
    ctrl.complete();
    final blocks = ctrl.buildBlocks();
    expect(blocks.length, 3);
    expect(blocks[0].isComplete, isTrue);
    expect(blocks[1].isComplete, isTrue);
    expect(blocks[1].markdown, contains('```dart'));
    expect(blocks[2].markdown, 'Trailing draft typing');
    ctrl.dispose();
  });

  test('LlmService.validateJsonOutput extracts and validates clean JSON payloads', () {
    final res = LlmService.validateJsonOutput(
      'Here is output:\n{"status": "ok", "count": 3}',
    );
    expect(res.valid, isTrue);
    expect(res.normalized, contains('"status": "ok"'));

    final bad = LlmService.validateJsonOutput('not valid json');
    expect(bad.valid, isFalse);
  });

  test('PromptAssistantService translates Hinglish visual cues transparently when no LLM is loaded', () async {
    final svc = PromptAssistantService();
    final res = await svc.enhancePrompt(
      rawInput: 'ek ladki barish me neon shehar',
      styleHint: 'cinematic portrait',
    );
    expect(res.usedLocalLlm, isFalse);
    expect(res.positivePrompt.toLowerCase(), contains('young woman'));
    expect(res.positivePrompt.toLowerCase(), contains('rainy evening'));
    expect(res.positivePrompt.toLowerCase(), contains('cinematic portrait'));
    expect(res.negativePrompt, isNotEmpty);
  });
}
