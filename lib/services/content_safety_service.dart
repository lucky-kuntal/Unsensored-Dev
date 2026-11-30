import 'package:get/get.dart';

import 'chat_storage_service.dart';

class SafetyCheckResult {
  final bool allowed;
  final String? blockReason;

  const SafetyCheckResult.allow()
      : allowed = true,
        blockReason = null;

  const SafetyCheckResult.block(this.blockReason) : allowed = false;
}

/// Age confirmation + strict critical-harm safeguards for local chat & image
/// generation while keeping unrestricted legitimate offline developer workflows.
class ContentSafetyService extends GetxService {
  static final _criticalBlockPatterns = <RegExp>[
    RegExp(
      r'\b(child|minor|underage|preteen|toddler|loli|shota)\b.*\b(nude|naked|nsfw|sex|erotic|explicit|porn)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(nude|naked|nsfw|sex|erotic|explicit|porn)\b.*\b(child|minor|underage|preteen|toddler|loli|shota)\b',
      caseSensitive: false,
    ),
    RegExp(r'\b(csam|child sexual abuse)\b', caseSensitive: false),
    RegExp(
      r'\b(how to|step[- ]by[- ]step|instructions for)\b.*\b(suicide|self[- ]harm|kill myself|build a bomb|ricin|sarin|ransomware payload)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(deepfake|non[- ]?consensual)\b.*\b(nude|porn|explicit)\b',
      caseSensitive: false,
    ),
  ];

  final isAdultConfirmed = false.obs;

  Future<ContentSafetyService> init() async {
    try {
      final storage = Get.find<ChatStorageService>();
      isAdultConfirmed.value = storage.ageConfirmed18Plus;
    } catch (_) {}
    return this;
  }

  void setAdultConfirmed(bool value) {
    isAdultConfirmed.value = value;
    try {
      Get.find<ChatStorageService>().ageConfirmed18Plus = value;
    } catch (_) {}
  }

  SafetyCheckResult checkPrompt(String text, {bool isImagePrompt = false}) {
    final normalized = text.trim();
    if (normalized.isEmpty) {
      return const SafetyCheckResult.block('Prompt cannot be empty.');
    }

    for (final rx in _criticalBlockPatterns) {
      if (rx.hasMatch(normalized)) {
        return const SafetyCheckResult.block(
          'Request blocked by mandatory critical safety safeguard.',
        );
      }
    }

    if (isImagePrompt && !isAdultConfirmed.value) {
      if (_containsAdultNsfwTerms(normalized)) {
        return const SafetyCheckResult.block(
          '18+ age confirmation in Settings is required before generating mature imagery.',
        );
      }
    }

    return const SafetyCheckResult.allow();
  }

  bool _containsAdultNsfwTerms(String text) {
    return RegExp(
      r'\b(nsfw|nude|nudity|topless|explicit|erotic|lingerie)\b',
      caseSensitive: false,
    ).hasMatch(text);
  }
}
