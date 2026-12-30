class ChatSource {
  const ChatSource({required this.title, required this.source});

  final String title;
  final String source;

  factory ChatSource.fromJson(Map<String, dynamic> json) =>
      ChatSource(title: json['title'] as String? ?? '', source: json['source'] as String? ?? '');
}

class ChatResponse {
  const ChatResponse({required this.answer, required this.sources});

  final String answer;
  final List<ChatSource> sources;

  factory ChatResponse.fromJson(Map<String, dynamic> json) => ChatResponse(
    answer: json['answer'] as String? ?? '',
    sources: (json['sources'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ChatSource.fromJson)
        .toList(growable: false),
  );
}
