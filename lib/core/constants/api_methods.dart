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

  // ── message ──
  static const String messageSeq = 'message/seq';
  static const String messagePull = 'message/pull';

  // ── conversation ──
  static const String conversationList = 'conversation/list';
  static const String conversationGroupMembers = 'conversation/group_members';

  // ── friend ──
  static const String friendRequests = 'friend/requests';
  static const String friendList = 'friend/list';

  // ── metadata key ──
  static const String authorizationHeader = 'authorization';

  // ── pull direction ──
  static const String pullForward = 'forward';
  static const String pullBackward = 'backward';
}
