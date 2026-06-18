import 'package:flutter/material.dart';

/// 聊天页面占位。
class ChatPage extends StatelessWidget {
  final String conversationId;

  const ChatPage({super.key, required this.conversationId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('会话 $conversationId')),
      body: const Center(child: Text('聊天页面')),
    );
  }
}
