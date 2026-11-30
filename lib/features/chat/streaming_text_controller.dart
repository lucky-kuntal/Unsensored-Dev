import 'dart:async';

import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';

/// Represents an immutable completed Markdown block above the live active
/// tail during token streaming so past paragraphs and fenced code blocks never
/// re-parse on every incoming token.
@immutable
class MarkdownStreamBlock {
  const MarkdownStreamBlock({
    required this.id,
    required this.markdown,
    required this.isComplete,
  });

  final String id;
  final String markdown;
  final bool isComplete;
}

/// Frame-coalesced, grapheme-safe streaming text controller.
///
/// Guarantees:
/// - `O(1)` amortized chunk ingestion via [StringBuffer] without intermediate
///   concatenation churn or widget rebuild storms on token bursts.
/// - Safe UTF-16 & Indic/Devanagari/Emoji grapheme cluster alignment via
///   `package:characters` so combined vowel matras or ZWJ emojis never flash torn
///   replacement runes mid-token.
/// - Clean separation between cached completed Markdown blocks and the single
///   mutable tail block, plus clean auto-scroll pause/resume support.
class StreamingTextController extends ChangeNotifier {
  StreamingTextController({
    this.flushInterval = const Duration(milliseconds: 20),
    this.maxGraphemesPerFrame = 28,
  });

  final Duration flushInterval;
  final int maxGraphemesPerFrame;

  final StringBuffer _rawBuffer = StringBuffer();
  String _displayedText = '';
  bool _isStreaming = false;
  bool _isCompleted = false;
  bool _autoScrollPausedByUser = false;
  int _unreadTokensWhilePaused = 0;

  Timer? _flushTimer;

  String get fullRawText => _rawBuffer.toString();
  String get displayedText => _displayedText;
  bool get isStreaming => _isStreaming;
  bool get isCompleted => _isCompleted;
  bool get autoScrollPausedByUser => _autoScrollPausedByUser;
  int get unreadTokensWhilePaused => _unreadTokensWhilePaused;

  /// Increments smoothly whenever the UI should track bottom of the chat list
  /// if [autoScrollPausedByUser] is false.
  bool get shouldAutoScroll => _isStreaming && !_autoScrollPausedByUser;

  /// Begins a new assistant generation session, clearing any stale buffer.
  void start() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _rawBuffer.clear();
    _displayedText = '';
    _isStreaming = true;
    _isCompleted = false;
    _autoScrollPausedByUser = false;
    _unreadTokensWhilePaused = 0;
    notifyListeners();
  }

  /// Stops token buffering cleanly when user interrupts or stream closes.
  void cancel() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _isStreaming = false;
    _displayedText = _sanitizeSpecialTokens(_rawBuffer.toString());
    notifyListeners();
  }

  /// Resets the controller to an idle empty state.
  void reset() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _rawBuffer.clear();
    _displayedText = '';
    _isStreaming = false;
    _isCompleted = false;
    _autoScrollPausedByUser = false;
    _unreadTokensWhilePaused = 0;
    notifyListeners();
  }

  /// Appends an incoming token fragment. Rapid token bursts coalesce on the
  /// frame tick cadence rather than triggering unbounded Markdown rebuilds.
  void appendChunk(String chunk) {
    if (chunk.isEmpty) return;
    if (!_isStreaming && _rawBuffer.isEmpty) {
      _isStreaming = true;
      _isCompleted = false;
    }
    _rawBuffer.write(chunk);
    if (_autoScrollPausedByUser) {
      _unreadTokensWhilePaused++;
    }
    _scheduleFlush();
  }

  /// Synchronizes directly to a pre-accumulated string (useful for GetX
  /// compatibility bridges during migration).
  void syncRawText(String fullText) {
    final current = _rawBuffer.toString();
    if (fullText == current) return;
    _rawBuffer
      ..clear()
      ..write(fullText);
    if (_autoScrollPausedByUser) {
      _unreadTokensWhilePaused++;
    }
    _scheduleFlush();
  }

  /// Seals the stream, flushes all remaining buffered graphemes immediately,
  /// strips any stray model control tokens, and notifies listeners once.
  void complete([String? finalOverride]) {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (finalOverride != null) {
      _rawBuffer
        ..clear()
        ..write(finalOverride);
    }
    _displayedText = _sanitizeSpecialTokens(_rawBuffer.toString()).trim();
    _isStreaming = false;
    _isCompleted = true;
    _unreadTokensWhilePaused = 0;
    notifyListeners();
  }

  void setUserPausedScroll(bool paused) {
    if (_autoScrollPausedByUser == paused) return;
    _autoScrollPausedByUser = paused;
    if (!paused) {
      _unreadTokensWhilePaused = 0;
    }
    notifyListeners();
  }

  void resumeAutoScroll() => setUserPausedScroll(false);

  void _scheduleFlush() {
    if (_flushTimer != null) return;
    _flushTimer = Timer.periodic(flushInterval, (_) => _flushFrame());
  }

  void _flushFrame() {
    final sanitizedTarget = _sanitizeSpecialTokens(_rawBuffer.toString());
    if (sanitizedTarget == _displayedText) {
      if (!_isStreaming) {
        _flushTimer?.cancel();
        _flushTimer = null;
      }
      return;
    }

    // Use Characters to slice ONLY on valid Unicode grapheme cluster boundaries
    // (critical for Hindi/Devanagari matras, conjuncts, and multi-codepoint emoji).
    final displayedChars = _displayedText.characters;
    final targetChars = sanitizedTarget.characters;

    if (targetChars.length <= displayedChars.length) {
      _displayedText = sanitizedTarget;
      notifyListeners();
      return;
    }

    // Hold a trailing lone high-surrogate or incomplete special tag suffix `<|`
    // until either more bytes arrive or stream completes.
    final nextCount =
        (displayedChars.length + maxGraphemesPerFrame).clamp(0, targetChars.length);
    var nextText = targetChars.take(nextCount).string;

    // Never leave an unclosed `<|` tag dangling on screen while streaming.
    final partialTagIdx = nextText.lastIndexOf('<|');
    if (partialTagIdx != -1 &&
        !nextText.substring(partialTagIdx).contains('|>') &&
        nextText.length - partialTagIdx <= 18) {
      nextText = nextText.substring(0, partialTagIdx);
    }

    if (nextText != _displayedText) {
      _displayedText = nextText;
      notifyListeners();
    }

    if (_displayedText == sanitizedTarget && !_isStreaming) {
      _flushTimer?.cancel();
      _flushTimer = null;
    }
  }

  /// Splits [displayedText] into completed immutable Markdown blocks plus the
  /// trailing active block so `MarkdownBody` parses only recent content per tick.
  List<MarkdownStreamBlock> buildBlocks() {
    final text = _displayedText;
    if (text.isEmpty) return const [];

    final blocks = <MarkdownStreamBlock>[];
    final lines = text.split('\n');
    final currentBlock = StringBuffer();
    var inFence = false;
    var blockIndex = 0;

    void emitBlock({required bool complete}) {
      final chunk = currentBlock.toString().trimRight();
      currentBlock.clear();
      if (chunk.isEmpty) return;
      blocks.add(
        MarkdownStreamBlock(
          id: 'blk_$blockIndex',
          markdown: chunk,
          isComplete: complete,
        ),
      );
      blockIndex++;
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trimLeft();

      if (trimmed.startsWith('```')) {
        if (!inFence && currentBlock.isNotEmpty) {
          emitBlock(complete: true);
        }
        inFence = !inFence;
        if (currentBlock.isNotEmpty) currentBlock.writeln();
        currentBlock.write(line);
        if (!inFence) {
          emitBlock(complete: true);
        }
        continue;
      }

      if (!inFence && trimmed.isEmpty && currentBlock.isNotEmpty) {
        emitBlock(complete: true);
        continue;
      }

      if (currentBlock.isNotEmpty) currentBlock.writeln();
      currentBlock.write(line);
    }

    if (currentBlock.isNotEmpty) {
      emitBlock(complete: _isCompleted && !inFence);
    }
    return blocks;
  }

  static final _specialTokenRegex = RegExp(
    r'<\|end\|>'
    r'|<\|eot_id\|>'
    r'|<\|endoftext\|>'
    r'|<\|im_end\|>'
    r'|<\|im_start\|>'
    r'|<end_of_turn>'
    r'|<start_of_turn>'
    r'|<\|assistant\|>'
    r'|<\|user\|>'
    r'|<\|system\|>'
    r'|<\|pad\|>'
    r'|</s>'
    r'|<s>'
    r'|\[INST\]'
    r'|\[/INST\]'
    r'|\[end\]',
  );

  static String _sanitizeSpecialTokens(String input) {
    if (!input.contains('<') && !input.contains('[')) return input;
    return input.replaceAll(_specialTokenRegex, '');
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    super.dispose();
  }
}
