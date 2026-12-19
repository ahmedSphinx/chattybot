import '../models/message.dart';
import '../providers/ai_provider.dart';

/// Rough token estimate: total characters ÷ 4.
/// Conservative heuristic — no tokeniser dependency.
int estimateTokenCount(List<Message> messages) {
  final totalChars = messages.fold<int>(0, (sum, m) => sum + m.content.length);
  return (totalChars / 4).ceil();
}

/// Estimate from a list of [ChatMessage] (pre-flight context check).
int estimateChatTokenCount(List<ChatMessage> messages) {
  final totalChars = messages.fold<int>(0, (sum, m) => sum + m.content.length);
  return (totalChars / 4).ceil();
}
