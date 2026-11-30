import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:get/get.dart';

import '../controllers/chat_controller.dart';
import '../design/design.dart';
import '../features/chat/streaming_text_controller.dart';
import '../models/message_model.dart';
import '../services/llm_service.dart';
import 'typing_indicator.dart';

/// Stateless + RepaintBoundary-isolated message cell for locked 120Hz scrolling.
class ChatBubble extends StatelessWidget {
  final MessageModel message;

  /// If true, this is the last AI message and we show speed info.
  final bool showSpeed;

  /// If true, subscribes inside this single bubble to [ChatController.streamedResponse]
  /// so per-token updates never rebuild the whole chat message ListView.
  final bool isStreaming;

  const ChatBubble({
    super.key,
    required this.message,
    this.showSpeed = false,
    this.isStreaming = false,
  });

  void _copy(BuildContext context) {
    if (message.content.isEmpty) return;
    Haptics.tick();
    Clipboard.setData(ClipboardData(text: message.content));
    showGlassToast(
      context,
      'Copied to clipboard',
      icon: Icons.copy_rounded,
    );
  }

  void _openContextMenu(BuildContext context, BuildContext anchorCtx) {
    if (message.content.isEmpty) return;
    Haptics.select();
    showIosMenu(
      context: context,
      anchorContext: anchorCtx,
      items: [
        IosMenuItem(
          label: 'Copy Message',
          icon: Icons.copy_rounded,
          onTap: () => _copy(context),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 600 ? 16.0 : 24.0;

    return RepaintBoundary(
      child: isUser
          ? _buildUserBubble(context, width, hPad)
          : _buildAiResponse(context, hPad),
    );
  }

  Widget _buildUserBubble(BuildContext context, double screenW, double hPad) {
    final fill = context.isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 8),
      child: Align(
        alignment: Alignment.centerRight,
        child: Builder(
          builder: (anchorCtx) => GestureDetector(
            onLongPress: () => _openContextMenu(context, anchorCtx),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: screenW * 0.80),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: fill,
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(Radii.bubble),
                    side: BorderSide(
                      color: context.isDark
                          ? IosPalette.glassHairline
                          : Colors.black.withValues(alpha: 0.05),
                      width: 0.5,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 11,
                  ),
                  child: Text(
                    message.content,
                    style: AppType.body.copyWith(
                      color: context.text,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAiResponse(BuildContext context, double hPad) {
    if (!isStreaming) {
      return _buildAiMarkdownContainer(context, hPad, message.content);
    }
    final chatCtrl = Get.find<ChatController>();
    return ListenableBuilder(
      listenable: chatCtrl.streamingController,
      builder: (context, _) {
        final ctrl = chatCtrl.streamingController;
        final blocks = ctrl.buildBlocks();
        if (blocks.isEmpty) {
          return Padding(
            padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 12),
            child: const Align(
              alignment: Alignment.centerLeft,
              child: TypingIndicator(),
            ),
          );
        }
        return _buildStreamingMarkdownContainer(
          context,
          hPad,
          blocks,
          isActivelyStreaming: ctrl.isStreaming,
        );
      },
    );
  }

  Widget _buildStreamingMarkdownContainer(
    BuildContext context,
    double hPad,
    List<MarkdownStreamBlock> blocks, {
    required bool isActivelyStreaming,
  }) {
    final sheet = _buildMarkdownStyleSheet(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < blocks.length; i++) ...[
            if (blocks[i].isComplete)
              _CachedMarkdownBlock(
                key: ValueKey('blk_${blocks[i].id}_${blocks[i].markdown.length}'),
                data: blocks[i].markdown,
                styleSheet: sheet,
              )
            else
              MarkdownBody(
                data: blocks[i].markdown,
                selectable: false,
                styleSheet: sheet,
              ),
            if (i < blocks.length - 1) const SizedBox(height: 8),
          ],
          if (isActivelyStreaming)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _StreamingCaretPulse(color: context.text),
            ),
        ],
      ),
    );
  }

  Widget _buildAiMarkdownContainer(
    BuildContext context,
    double hPad,
    String content,
  ) {
    final sheet = _buildMarkdownStyleSheet(context);
    return Builder(
      builder: (anchorCtx) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: () => _openContextMenu(context, anchorCtx),
        child: Padding(
          padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MarkdownBody(
                data: content,
                selectable: true,
                styleSheet: sheet,
              ),
              if (content.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      PressScale(
                        onTap: () => _copy(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.copy_rounded,
                                size: 14,
                                color: context.textM,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Copy',
                                style: AppType.caption.copyWith(
                                  color: context.textM,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Builder(
                        builder: (moreCtx) => PressScale(
                          onTap: () => _openContextMenu(context, moreCtx),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Icon(
                              Icons.more_horiz_rounded,
                              size: 16,
                              color: context.textD,
                            ),
                          ),
                        ),
                      ),
                      if (showSpeed) ...[
                        const SizedBox(width: 10),
                        Obx(() {
                          final llm = Get.find<LlmService>();
                          final speed = llm.isGenerating.value
                              ? llm.tokensPerSecond.value
                              : llm.lastGenerationSpeed.value;
                          if (speed <= 0) return const SizedBox.shrink();
                          return TagCapsule(
                            '${speed.toStringAsFixed(1)} t/s',
                            icon: Icons.bolt_rounded,
                            color: context.textM,
                          );
                        }),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  MarkdownStyleSheet _buildMarkdownStyleSheet(BuildContext context) {
    return MarkdownStyleSheet(
      p: AppType.body.copyWith(color: context.text, height: 1.58),
      h1: AppType.title2.copyWith(color: context.text),
      h2: AppType.title3.copyWith(color: context.text),
      h3: AppType.headline.copyWith(color: context.text),
      strong: AppType.body.copyWith(
        color: context.text,
        fontWeight: FontWeight.w600,
      ),
      em: AppType.body.copyWith(
        color: context.text,
        fontStyle: FontStyle.italic,
      ),
      code: AppType.mono.copyWith(
        color: context.text,
        backgroundColor: context.cellRaised.withValues(alpha: 0.7),
      ),
      codeblockDecoration: ShapeDecoration(
        color: context.cell,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(Radii.row),
          side: BorderSide(color: context.separator, width: 0.5),
        ),
      ),
      codeblockPadding: const EdgeInsets.all(14),
      blockquoteDecoration: BoxDecoration(
        color: context.selectionFill.withValues(alpha: 0.06),
        border: Border(
          left: BorderSide(color: context.textD, width: 2.5),
        ),
      ),
      blockquotePadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 8,
      ),
      listBullet: AppType.body.copyWith(color: context.textM),
      tableHead: AppType.subhead.copyWith(
        fontWeight: FontWeight.w600,
        color: context.text,
      ),
      tableBody: AppType.subhead.copyWith(color: context.text),
      tableBorder: TableBorder.all(color: context.separator, width: 0.5),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 8,
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: context.separator, width: 0.5),
        ),
      ),
    );
  }
}

/// Caches a finalized Markdown block (`paragraph`, `codeblock`, `table`) via
/// `RepaintBoundary` + `AutomaticKeepAliveClientMixin` so scrolling and tail
/// streaming do not repeatedly re-parse earlier blocks.
class _CachedMarkdownBlock extends StatefulWidget {
  const _CachedMarkdownBlock({
    super.key,
    required this.data,
    required this.styleSheet,
  });

  final String data;
  final MarkdownStyleSheet styleSheet;

  @override
  State<_CachedMarkdownBlock> createState() => _CachedMarkdownBlockState();
}

class _CachedMarkdownBlockState extends State<_CachedMarkdownBlock>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RepaintBoundary(
      child: MarkdownBody(
        data: widget.data,
        selectable: false,
        styleSheet: widget.styleSheet,
      ),
    );
  }
}

class _StreamingCaretPulse extends StatefulWidget {
  const _StreamingCaretPulse({required this.color});

  final Color color;

  @override
  State<_StreamingCaretPulse> createState() => _StreamingCaretPulseState();
}

class _StreamingCaretPulseState extends State<_StreamingCaretPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.25, end: 1.0).animate(_anim),
      child: Container(
        width: 8,
        height: 3,
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
