/// 路由路径常量。
///
/// router/ 和 auth_guard 中所有路径字符串需引用此处常量，禁止硬编码。
class RoutePaths {
  RoutePaths._();

  static const String authPrefix = '/auth';
  static const String login = '/auth/login';
  static const String register = '/auth/register';
  static const String conversations = '/conversations';
  static const String contacts = '/contacts';
  static const String profile = '/profile';
  static const String profileSettings = '/profile/settings';
  static const String contactsRequests = '/contacts/requests';
  static const String contactsAdd = '/contacts/add';
  static const String friendProfile = '/contacts/:uid';
  static const String createGroup = '/group/create';
  static const String groupList = '/groups';
  static const String groupInfo = '/group/:groupId';
  static const String modelSetup = '/model-setup';

  // AI 助手
  static const String aiAssistant = '/ai-assistant';
  static const String characterCreate = '/ai-assistant/character/create';
  static const String aiSkills = '/ai-skills';
  static const String aiProviders = '/ai-providers';

  // 法律文档（未登录可访问，见 AuthGuard 白名单）
  static const String legalPrefix = '/legal';
  static const String userAgreement = '/legal/user-agreement';
  static const String privacyPolicy = '/legal/privacy-policy';

  // 非 Release：调试工具
  static const String debugPrefix = '/debug';
  static const String ipConfig = '/ip-config';
  static const String logViewer = '$debugPrefix/logs';
  static const String connectionDebug = '$debugPrefix/connection';
}
