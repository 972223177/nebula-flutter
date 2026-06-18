import 'package:flutter/material.dart';

/// 创建群组页面占位。
class CreateGroupPage extends StatelessWidget {
  const CreateGroupPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('创建群聊')),
      body: const Center(child: Text('创建群聊页面')),
    );
  }
}
