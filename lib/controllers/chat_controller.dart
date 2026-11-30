import 'dart:async';

import 'package:get/get.dart';

import '../features/chat/streaming_text_controller.dart';
import '../models/chat_model.dart';
import '../models/message_model.dart';
import '../services/chat_storage_service.dart';
import '../services/llm_service.dart';

class ChatController extends GetxController {
  final LlmService _llm = Get.find<LlmService>();
  final ChatStorageService _storage = Get.find<ChatStorageService>();

  final chats = <ChatModel>[].obs;
  final activeChatId = RxnString();
  final isGenerating = false.obs;

  /// Smooth frame-coalesced, grapheme-safe streaming controller used by the
  /// active assistant bubble to avoid full Markdown rebuilds on every token.
  final StreamingTextController streamingController = StreamingTextController();

  /// Legacy mirror updated alongside [streamingController] for subscribers.
  final streamedResponse = ''.obs;
  final streamingChatId = RxnString();
  final streamingMsgIndex = (-1).obs;

  final temperature = 0.7.obs;
  final systemPrompt = ''.obs;
  final jsonMode = false.obs;

  StreamSubscription<String>? _genSub;

  @override
  void onInit() {
    super.onInit();
    _loadChats();
    temperature.value = _storage.defaultTemperature;
    systemPrompt.value = _storage.globalSystemPrompt;
    jsonMode.value = _storage.jsonModeEnabled;
    streamingController.addListener(_mirrorStreamText);
  }

  void _mirrorStreamText() {
    if (streamingController.displayedText != streamedResponse.value) {
      streamedResponse.value = streamingController.displayedText;
    }
  }

  void _loadChats() {
    chats.value = _storage.getAllChats();
  }

  ChatModel? get activeChat {
    if (activeChatId.value == null) return null;
    try {
      return chats.firstWhere((c) => c.id == activeChatId.value);
    } catch (_) {
      return null;
    }
  }

  void newChat() {
    final chat = ChatModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      systemPrompt: systemPrompt.value,
    );
    chats.insert(0, chat);
    _storage.saveChat(chat);
    activeChatId.value = chat.id;
  }

  void switchChat(String id) {
    activeChatId.value = id;
    final chat = activeChat;
    if (chat != null) {
      systemPrompt.value = chat.systemPrompt;
    }
  }

  void deleteChat(String id) {
    chats.removeWhere((c) => c.id == id);
    _storage.deleteChat(id);
    if (activeChatId.value == id) {
      activeChatId.value = chats.isNotEmpty ? chats.first.id : null;
    }
  }

  Future<void> sendMessage(String text, {String? modelFilename}) async {
    if (text.trim().isEmpty) return;
    final chat = activeChat;
    if (chat == null) return;

    final userMsg = MessageModel(role: MessageRole.user, content: text.trim());
    chat.messages.add(userMsg);
    chat.autoTitle();
    chat.updatedAt = DateTime.now();

    if (chat.modelId.isEmpty && modelFilename != null) {
      chat.modelId = modelFilename;
    }

    _storage.saveChat(chat);
    chats.refresh();

    final history = chat.messages
        .where((m) => !m.isSystem)
        .map((m) => m.toLlamaMessage())
        .toList();

    isGenerating.value = true;
    streamedResponse.value = '';
    streamingController.start();

    final aiMsg = MessageModel(role: MessageRole.assistant, content: '');
    chat.messages.add(aiMsg);
    streamingChatId.value = chat.id;
    streamingMsgIndex.value = chat.messages.length - 1;
    chats.refresh();

    try {
      final stream = _llm.generate(
        messages: history,
        systemPrompt: chat.systemPrompt.isNotEmpty
            ? chat.systemPrompt
            : systemPrompt.value,
        temperature: temperature.value,
        jsonMode: jsonMode.value,
      );

      await for (final token in stream) {
        streamingController.appendChunk(token);
      }
      streamingController.complete();
      aiMsg.content = streamingController.displayedText;
      if (jsonMode.value) {
        final checked = LlmService.validateJsonOutput(aiMsg.content);
        if (checked.valid) {
          aiMsg.content = '```json\n${checked.normalized}\n```';
        }
      }
    } catch (e) {
      streamingController.cancel();
      if (streamingController.displayedText.isNotEmpty) {
        aiMsg.content = streamingController.displayedText;
      } else if (aiMsg.content.isEmpty) {
        aiMsg.content = '⚠ Error: ${e.toString().replaceFirst('Bad state: ', '')}';
      }
    } finally {
      if (aiMsg.content.isEmpty && streamingController.displayedText.isNotEmpty) {
        aiMsg.content = streamingController.displayedText;
      }
      streamingController.reset();
      isGenerating.value = false;
      streamingChatId.value = null;
      streamingMsgIndex.value = -1;
      streamedResponse.value = '';
      chat.updatedAt = DateTime.now();
      _storage.saveChat(chat);
      chats.refresh();
    }
  }

  void stopGeneration() {
    _llm.stopGeneration();
    streamingController.cancel();
    isGenerating.value = false;
  }

  void toggleJsonMode(bool enabled) {
    jsonMode.value = enabled;
    _storage.jsonModeEnabled = enabled;
  }

  void updateSystemPrompt(String prompt) {
    systemPrompt.value = prompt;
    final chat = activeChat;
    if (chat != null) {
      chat.systemPrompt = prompt;
      _storage.saveChat(chat);
    }
  }

  void setGlobalSystemPrompt(String prompt) {
    systemPrompt.value = prompt;
    _storage.globalSystemPrompt = prompt;
  }

  void clearGlobalSystemPrompt() {
    systemPrompt.value = '';
    _storage.globalSystemPrompt = '';
  }

  void updateTemperature(double temp) {
    temperature.value = temp;
    _storage.defaultTemperature = temp;
  }

  @override
  void onClose() {
    streamingController.removeListener(_mirrorStreamText);
    streamingController.dispose();
    _genSub?.cancel();
    super.onClose();
  }
}
