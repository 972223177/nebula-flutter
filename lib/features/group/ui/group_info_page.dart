import 'package:flutter/material.dart';

/// 群信息页面占位。
class GroupInfoPage extends StatelessWidget {
  final String groupId;

  const GroupInfoPage({super.key, required this.groupId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('群 $groupId')),
      body: const Center(child: Text('群信息页面')),
    );
  }
}
