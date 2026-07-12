import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/ai_message.dart';
import '../services/serial_write_queue.dart';

/// 聊天记录 Repository（SharedPreferences 持久化）。
class AiChatHistoryRepo {
  static const _key = 'ai_assistant_messages';
  static const int kMaxMessages = 500;

  final SerialWriteQueue _writeQueue = SerialWriteQueue();

  late SharedPreferences _prefs;

  Future<void> init(SharedPreferences prefs) async {
    _prefs = prefs;
  }

  /// 读取全部消息。
  Future<List<AiMessage>> loadAll() async {
    try {
      final raw = _prefs.getString(_key);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => AiMessage.fromJson(e as Map<String, dynamic>))
          .where((m) => m.id.isNotEmpty && m.content.isNotEmpty)
          .toList();
    } on Object {
      await _safeClear();
      return [];
    }
  }

  /// 追加一条消息（串行写入）。
  Future<void> append(AiMessage message) async {
    await _writeQueue.add(() async {
      final messages = await loadAll();
      if (messages.length >= kMaxMessages) {
        messages.removeAt(0);
      }
      messages.add(message);
      await _saveInternal(messages);
    });
  }

  /// 全量覆写。
  Future<void> saveAll(List<AiMessage> messages) async {
    await _writeQueue.add(() async {
      final trimmed = messages.length > kMaxMessages
          ? messages.sublist(messages.length - kMaxMessages)
          : messages;
      await _saveInternal(trimmed);
    });
  }

  /// 清空全部。
  Future<void> clear() async {
    await _writeQueue.add(() async {
      await _prefs.remove(_key);
    });
  }

  Future<void> _saveInternal(List<AiMessage> messages) async {
    final json = jsonEncode(messages.map((m) => m.toJson()).toList());
    await _prefs.setString(_key, json);
  }

  Future<void> _safeClear() async {
    await _prefs.remove(_key);
  }
}
