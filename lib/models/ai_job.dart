enum AiJobState {
  idle,
  preparing,
  loading,
  running,
  paused,
  cancelling,
  cancelled,
  recovering,
  failed,
  completed,
}

enum AiWorkloadType {
  llmLoad,
  llmChat,
  llmBenchmark,
  imageLoad,
  imageGenerate,
  apiChat,
  apiImage,
}

class AiJobSnapshot {
  final String id;
  final AiWorkloadType type;
  final AiJobState state;
  final String modelId;
  final String statusMessage;
  final double progress;
  final DateTime startedAt;
  final DateTime updatedAt;
  final String? errorMessage;

  const AiJobSnapshot({
    required this.id,
    required this.type,
    required this.state,
    required this.modelId,
    required this.statusMessage,
    required this.progress,
    required this.startedAt,
    required this.updatedAt,
    this.errorMessage,
  });

  factory AiJobSnapshot.idle() {
    final now = DateTime.now();
    return AiJobSnapshot(
      id: 'idle',
      type: AiWorkloadType.llmChat,
      state: AiJobState.idle,
      modelId: '',
      statusMessage: 'Idle',
      progress: 0,
      startedAt: now,
      updatedAt: now,
    );
  }

  bool get isActive =>
      state == AiJobState.preparing ||
      state == AiJobState.loading ||
      state == AiJobState.running ||
      state == AiJobState.cancelling ||
      state == AiJobState.recovering;

  AiJobSnapshot copyWith({
    AiJobState? state,
    String? statusMessage,
    double? progress,
    DateTime? updatedAt,
    String? errorMessage,
  }) {
    return AiJobSnapshot(
      id: id,
      type: type,
      state: state ?? this.state,
      modelId: modelId,
      statusMessage: statusMessage ?? this.statusMessage,
      progress: progress ?? this.progress,
      startedAt: startedAt,
      updatedAt: updatedAt ?? DateTime.now(),
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}
