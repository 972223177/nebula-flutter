import 'package:nebula_flutter/core/services/llm/manifest/output_filter_port.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';

/// [OutputFilterPort] 的 feature 实现：适配既有 [OutputFilter]（SVC-03）。
///
/// 桥接 core 端口与 feature 实现（core 单向依赖铁律：core 只定义接口，
/// feature 实现、组合根注入）。单例复用 [OutputFilter]（其敏感词词库由
/// [SensitiveWordNotifier] 登录后动态拉取）。
class OutputFilterPortAdapter implements OutputFilterPort {
  final OutputFilter _inner;

  OutputFilterPortAdapter(this._inner);

  @override
  Future<String> filter(String text) => _inner.filter(text);

  @override
  String enforceLength(String text, {int maxChars = 200}) =>
      _inner.enforceLength(text, maxChars: maxChars);
}
