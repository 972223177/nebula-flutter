import 'package:uuid/uuid.dart';

/// 消息角色。
enum AiMessageRole { user, assistant, system }

/// AI 助手消息 Domain Model。
class AiMessage {
  final String id;
  final AiMessageRole role;
  final String content;
  final int createdAt; // ms 时间戳
  final int tokenCount; // 估算 token 数（压缩裁剪用）

  const AiMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.tokenCount = 0,
  });

  factory AiMessage.create({
    required AiMessageRole role,
    required String content,
    int? createdAt,
  }) {
    return AiMessage(
      id: const Uuid().v4(),
      role: role,
      content: content,
      createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
      tokenCount: _estimateTokens(content),
    );
  }

  /// 估算 token 数（中文 1.5/char + 其他 0.3/char）。
  static int _estimateTokens(String text) {
    final chineseChars =
        RegExp(r'[\u4e00-\u9fff\u3400-\u4dbf]').allMatches(text).length;
    final otherChars = text.length - chineseChars;
    return (chineseChars * 1.5 + otherChars * 0.3).ceil();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role.name,
        'content': content,
        'createdAt': createdAt,
        'tokenCount': tokenCount,
      };

  factory AiMessage.fromJson(Map<String, dynamic> json) {
    return AiMessage(
      id: json['id'] as String? ?? '',
      role: AiMessageRole.values.firstWhere(
        (r) => r.name == json['role'],
        orElse: () => AiMessageRole.user,
      ),
      content: json['content'] as String? ?? '',
      createdAt: json['createdAt'] as int? ?? 0,
      tokenCount: json['tokenCount'] as int? ?? 0,
    );
  }
}
