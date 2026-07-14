/// AI 助手角色预设 Model。
class CharacterRole {
  final String id; // builtin_default / UUID（自定义）
  final String name; // "默认"
  final String icon; // "🤖"
  final String description; // 一句话描述
  final String systemPrompt; // 完整 Prompt
  final bool isBuiltin; // 内置不可删
  final int maxTokens; // 上下文窗口上限

  const CharacterRole({
    required this.id,
    required this.name,
    required this.icon,
    required this.description,
    required this.systemPrompt,
    this.isBuiltin = false,
    this.maxTokens = 2048,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'icon': icon,
        'description': description,
        'systemPrompt': systemPrompt,
        'isBuiltin': isBuiltin,
        'maxTokens': maxTokens,
      };

  factory CharacterRole.fromJson(Map<String, dynamic> json) {
    return CharacterRole(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      icon: json['icon'] as String? ?? '🤖',
      description: json['description'] as String? ?? '',
      systemPrompt: json['systemPrompt'] as String? ?? '',
      isBuiltin: json['isBuiltin'] as bool? ?? false,
      maxTokens: json['maxTokens'] as int? ?? 2048,
    );
  }
}
