/// gRPC API 方法名常量（`模块/方法` 格式）。
///
/// 所有 Repository 需引用此处常量，禁止硬编码方法名字符串。
class ApiMethods {
  ApiMethods._();

  // ── gRPC service ──
  static const String grpcServicePath = '/nebula.chat.ChatService/chat';

  // ── user ──
  static const String userLogin = 'user/login';
  static const String userRegister = 'user/register';
  static const String userGetProfile = 'user/getProfile';
  static const String userSearch = 'user/search';
  static const String userBatchGet = 'user/batchGet';
  static const String userLogout = 'user/logout';

  // ── message ──
  static const String messageSeq = 'message/seq';
  static const String messagePull = 'message/pull';
  static const String messageRead = 'message/read';

  // ── conversation ──
  static const String conversationList = 'conversation/list';
  static const String conversationGroupMembers = 'conversation/group_members';
  static const String conversationDelete = 'conversation/delete';
  static const String conversationCreatePrivate = 'conversation/create_private';

  // ── group (Phase 3) ──
  static const String groupCreate = 'conversation/create_group';
  static const String groupInvite = 'conversation/invite_member';
  static const String groupLeave = 'conversation/leave_group';
  static const String groupKick = 'conversation/kick_member';
  static const String groupEdit = 'conversation/edit_group_info';

  // ── chat ──
  static const String chatSend = 'chat/send';

  // ── external service ──
  /// 天气查询（和风天气），走服务端代理以保护 API Key 和配额。
  static const String externalQueryWeather = 'external/query_weather';
  /// 网页搜索（Serper API），走服务端代理以保护 API Key 和配额。
  static const String externalWebSearch = 'external/web_search';
  /// 外部服务发现（LLM Agent 工具目录），返回当前可用服务清单及客户端缓存建议。
  static const String externalListServices = 'external/list_services';
  /// 外部服务通用调用（LLM Agent 工具执行入口），按 service_id 路由执行。
  static const String externalCallService = 'external/call_service';

  // ── privacy ──
  static const String userSetPrivacy = 'user/setPrivacy';
  static const String userGetPrivacy = 'user/getPrivacy';

  // ── friend ──
  static const String friendRequests = 'friend/requests';
  static const String friendList = 'friend/list';
  static const String friendAdd = 'friend/add';
  static const String friendAccept = 'friend/accept';
  static const String friendReject = 'friend/reject';
  static const String friendDelete = 'friend/delete';
  static const String friendBatchCheck = 'friend/batchCheck';

  // ── sensitive word（服务端动态拉取） ──
  /// 敏感词词库分页下载（需登录）。客户端启动后拉取全量词库用于本地过滤。
  static const String sensitiveWordDownload = 'system/sensitive_word_download';

  /// 敏感词词库手动重载（管理员白名单）。强制从源重新拉取并重建，成功后推送更新通知。
  static const String sensitiveWordReload = 'admin/sensitive_word_reload';

  // ── metadata key ──
  static const String authorizationHeader = 'authorization';

  // ── pull direction ──
  static const String pullForward = 'forward';
  static const String pullBackward = 'backward';
}
