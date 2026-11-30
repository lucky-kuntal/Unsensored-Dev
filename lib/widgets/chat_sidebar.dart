import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/chat_controller.dart';
import '../design/design.dart';
import '../models/chat_model.dart';

class ChatSidebar extends StatelessWidget {
  final VoidCallback onNewChat;
  final ValueChanged<String> onSelectChat;
  final ValueChanged<String> onDeleteChat;
  final bool showNewChatButton;

  const ChatSidebar({
    super.key,
    required this.onNewChat,
    required this.onSelectChat,
    required this.onDeleteChat,
    this.showNewChatButton = true,
  });

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static String _relativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m';
    if (diff.inDays < 1) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return '${dt.day}/${dt.month}';
  }

  Future<bool> _confirmDelete(
    BuildContext context,
    String chatId,
    String chatTitle, {
    bool callDelete = true,
  }) async {
    Haptics.warn();
    final ok = await showGlassAlert<bool>(
      context: context,
      title: 'Delete Conversation?',
      message: '"$chatTitle" will be permanently deleted from this device.',
      actions: [
        const GlassAlertAction(label: 'Cancel', value: false),
        const GlassAlertAction(
          label: 'Delete',
          value: true,
          isDestructive: true,
          isDefault: true,
        ),
      ],
    );
    if (ok == true) {
      if (callDelete) onDeleteChat(chatId);
      return true;
    }
    return false;
  }

  void _openRowMenu(BuildContext context, BuildContext anchor, ChatModel chat) {
    Haptics.select();
    showIosMenu(
      context: context,
      anchorContext: anchor,
      items: [
        IosMenuItem(
          label: 'Open Chat',
          icon: Icons.chat_bubble_outline_rounded,
          onTap: () => onSelectChat(chat.id),
        ),
        const IosMenuItem.divider(),
        IosMenuItem(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          destructive: true,
          onTap: () => _confirmDelete(context, chat.id, chat.title),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<ChatController>();

    return Column(
      children: [
        if (showNewChatButton)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: CapsuleButton(
              label: 'New Chat',
              icon: Icons.add_rounded,
              style: CapsuleStyle.tinted,
              expand: true,
              onPressed: () {
                Haptics.select();
                onNewChat();
              },
            ),
          ),
        Expanded(
          child: Obx(() {
            final chats = ctrl.chats;
            final activeId = ctrl.activeChatId.value;
            if (chats.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.forum_outlined,
                        size: 34,
                        color: context.textD,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No conversations yet',
                        style: AppType.subhead.copyWith(color: context.textM),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Start a chat and it stays private on device.',
                        textAlign: TextAlign.center,
                        style: AppType.caption.copyWith(color: context.textD),
                      ),
                    ],
                  ),
                ),
              );
            }

            final now = DateTime.now();
            final today = <ChatModel>[];
            final earlier = <ChatModel>[];
            for (final c in chats) {
              if (_isSameDay(c.updatedAt, now)) {
                today.add(c);
              } else {
                earlier.add(c);
              }
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
              children: [
                if (today.isNotEmpty) ...[
                  _SectionHeader(label: 'Today'),
                  for (final chat in today)
                    _buildRow(context, chat, chat.id == activeId),
                  const SizedBox(height: 14),
                ],
                if (earlier.isNotEmpty) ...[
                  _SectionHeader(label: 'Earlier'),
                  for (final chat in earlier)
                    _buildRow(context, chat, chat.id == activeId),
                ],
              ],
            );
          }),
        ),
        PressScale(
          pressedScale: 0.98,
          onTap: () {
            Haptics.select();
            if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) {
              Navigator.pop(context);
            }
            Get.toNamed('/developer');
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: context.separator, width: 0.5),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  padding: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFA855F7).withValues(alpha: 0.75),
                      width: 1.2,
                    ),
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      'assets/images/lucky_kuntal_avatar.jpg',
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Built by Lucky Kuntal',
                        style: AppType.caption.copyWith(
                          color: context.textM,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '@lucky-kuntal · Offline',
                        style: AppType.caption2.copyWith(color: context.textD),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 17, color: context.textD),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRow(BuildContext context, ChatModel chat, bool isActive) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Dismissible(
        key: ValueKey('chat_${chat.id}'),
        direction: DismissDirection.endToStart,
        confirmDismiss: (_) async {
          final confirmed = await _confirmDelete(
            context,
            chat.id,
            chat.title,
            callDelete: false,
          );
          if (confirmed) {
            onDeleteChat(chat.id);
          }
          return confirmed;
        },
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 16),
          decoration: ShapeDecoration(
            color: AppColors.red,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(Radii.row),
            ),
          ),
          child: const Icon(
            Icons.delete_outline_rounded,
            color: Colors.white,
            size: 20,
          ),
        ),
        child: Builder(
          builder: (rowCtx) => PressScale(
            pressedScale: 0.98,
            onTap: () {
              Haptics.tick();
              onSelectChat(chat.id);
            },
            onLongPress: () => _openRowMenu(context, rowCtx, chat),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: ShapeDecoration(
                color: isActive ? context.selectionFill : Colors.transparent,
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(Radii.row),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isActive
                        ? Icons.chat_bubble_rounded
                        : Icons.chat_bubble_outline_rounded,
                    size: 16,
                    color: isActive ? context.text : context.textM,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      chat.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.subhead.copyWith(
                        color: isActive ? context.text : context.textM,
                        fontWeight:
                            isActive ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _relativeTime(chat.updatedAt),
                    style: AppType.caption2.copyWith(color: context.textD),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Text(
        label.toUpperCase(),
        style: AppType.sectionHeader.copyWith(color: context.textD),
      ),
    );
  }
}
