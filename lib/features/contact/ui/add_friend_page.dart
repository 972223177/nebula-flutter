import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/top_notification.dart';
import '../../../generated/nebula/user/user.pb.dart';
import '../providers/contact_notifier.dart';

/// 添加好友页。
class AddFriendPage extends ConsumerStatefulWidget {
  const AddFriendPage({super.key});

  @override
  ConsumerState<AddFriendPage> createState() => _AddFriendPageState();
}

class _AddFriendPageState extends ConsumerState<AddFriendPage> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  List<UserBrief>? _results;
  bool _isSearching = false;
  String? _error;

  @override
  void dispose() {
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String keyword) {
    _debounce?.cancel();
    if (keyword.trim().isEmpty) {
      setState(() {
        _results = null;
        _isSearching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _doSearch(keyword.trim());
    });
  }

  Future<void> _doSearch(String keyword) async {
    setState(() {
      _isSearching = true;
      _error = null;
    });
    try {
      final notifier = ref.read(contactNotifierProvider.notifier);
      final resp = await notifier.searchUser(keyword);
      setState(() {
        _results = resp.users.toList();
        _isSearching = false;
      });
    } catch (e) {
      setState(() {
        _error = '$e';
        _isSearching = false;
      });
    }
  }

  Future<void> _addFriend(int toUid) async {
    try {
      await ref
          .read(contactNotifierProvider.notifier)
          .addFriend(toUid, message: '你好');
      if (mounted) {
        TopNotification.showSuccess(context, '好友申请已发送');
      }
    } catch (e) {
      if (mounted) {
        TopNotification.showError(context, '添加失败: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('添加好友')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '搜索用户名...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: _onSearchChanged,
            ),
          ),
          if (_isSearching)
            const Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ),
          if (_results != null && !_isSearching)
            Expanded(
              child: _results!.isEmpty
                  ? const Center(child: Text('未找到用户'))
                  : ListView.builder(
                      itemCount: _results!.length,
                      itemBuilder: (context, index) {
                        final user = _results![index];
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                theme.colorScheme.primaryContainer,
                            child: Text(
                              (user.displayName.isNotEmpty
                                      ? user.displayName[0]
                                      : '?')
                                  .toUpperCase(),
                            ),
                          ),
                          title: Text(user.displayName.isNotEmpty
                              ? user.displayName
                              : user.username),
                          trailing: TextButton(
                            onPressed: () => _addFriend(user.uid.toInt()),
                            child: const Text('添加'),
                          ),
                        );
                      },
                    ),
            ),
        ],
      ),
    );
  }
}
