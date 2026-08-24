/// OutputFilter 端口（core 接口，Skill 动态化 §6.2）。
///
/// [ManifestSkill] 的 `singleLlmWithFilter` 模式需要输出过滤（敏感词 + 长度钳制）。
/// 过滤实现（`features/ai/data/output_filter.dart` 的 [OutputFilter]）在 feature 层，
/// core 不得反向依赖 feature——故抽象本端口，feature 层实现、组合根注入。
///
/// 与 `core/services/auth/auth_port.dart` 同模式（已验证）。
abstract class OutputFilterPort {
  /// 过滤文本（敏感词打码 + NFKC 归一化）。
  Future<String> filter(String text);

  /// 超长截断并追加 `…`（保留 [maxChars] 内）。
  String enforceLength(String text, {int maxChars = 200});
}
