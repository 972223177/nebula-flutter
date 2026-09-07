import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/utils/generation_guard.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';

/// 模型管理全局状态。
///
/// 仅描述「是否启用 AI / 默认模型 id / 已下载模型 id 列表」配置面，
/// 不持有推理引擎（由 [ModelManager] 负责）。
sealed class ModelProviderState {
  const ModelProviderState();
}

/// 初始态（未就绪 / 登出后 reset）。
final class ModelProviderInitial extends ModelProviderState {
  const ModelProviderInitial();
}

/// 就绪态：暴露配置面供 UI 消费。
final class ModelProviderReady extends ModelProviderState {
  /// 是否启用端侧 AI。
  final bool aiEnabled;

  /// 默认模型 id（null 表示尚未设定，运行时走 RAM 路由）。
  final String? defaultModelId;

  /// 已下载（落盘）模型 id 列表。
  final List<String> downloadedIds;

  const ModelProviderReady({
    required this.aiEnabled,
    required this.defaultModelId,
    required this.downloadedIds,
  });
}

/// 错误态。
final class ModelProviderError extends ModelProviderState {
  /// 错误描述。
  final String detail;

  const ModelProviderError(this.detail);
}

/// 模型管理 Notifier（全局生命周期）。
///
/// 职责：默认模型 RAM 路由（D-03）、SharedPreferences 配置持久化
/// （ai_enabled_pref / ai_model_config）、auth 联动（登出强制 unload + reset）。
/// 不持有推理引擎，加载/卸载委托 [ModelManager]。
class ModelProvider extends Notifier<ModelProviderState> {
  static final _log = const NebulaLogger('ModelProvider');

  late final ModelManager _manager;
  late final ModelStorageRepository _storage;

  static const String _aiEnabledKey = 'ai_enabled_pref';
  static const String _configKey = 'ai_model_config';

  bool _aiEnabled = false;
  String? _defaultModelId;

  /// 构建代次计数：每次 [build] 重建自增。
  ///
  /// 用于守护异步回填 [refreshDownloadedIds]：目录扫描为异步，若期间发生登出
  /// （state 重置为 [ModelProviderInitial]）或重新登录触发 [build] 重建（产生
  /// 新的代次），旧异步返回后必须以「代次已失效」为由丢弃结果，避免用过期
  /// 的 `_aiEnabled` / `_defaultModelId` 覆盖新 state（P-5 正确性护栏）。
  ///
  /// 计数机制抽为通用工具 [GenerationGuard]（`core/utils`，TokenService /
  /// OutputFilter 同型守卫共用）。
  final GenerationGuard _generationGuard = GenerationGuard();

  /// 已下载 id 列表（从 state 派生，便于其他方法重建 Ready）。
  List<String> get _currentIds => switch (state) {
        ModelProviderReady(:final downloadedIds) => downloadedIds,
        _ => const <String>[],
      };

  @override
  ModelProviderState build() {
    _manager = ref.watch(modelManagerProvider);
    _storage = ref.watch(modelStorageRepositoryProvider);
    final prefs = ref.watch(sharedPreferencesProvider);

    _aiEnabled = prefs.getBool(_aiEnabledKey) ?? false;
    _defaultModelId = _readConfig(prefs)?['defaultModelId'] as String?;

    // auth 联动：登出强制 unload + state reset 为 initial。
    ref.listen(authNotifierProvider, (_, next) {
      if (next is AuthUnauthenticated) {
        unawaited(_manager.forceUnload());
        state = const ModelProviderInitial();
      }
    });

    // 扫描目录完成（用户手动放入 GGUF 后）同步刷新已下载列表，使聊天 AI 可用性判定
    // 与「已检测到模型」区保持一致，无需用户在扫描之外再做额外动作。
    ref.listen(modelScanNotifierProvider, (_, _) {
      unawaited(refreshDownloadedIds());
    });

    state = ModelProviderReady(
      aiEnabled: _aiEnabled,
      defaultModelId: _defaultModelId,
      downloadedIds: const <String>[],
    );
    _log.info('ModelProvider 就绪: aiEnabled=$_aiEnabled 默认模型=$_defaultModelId');
    // 异步回填已下载列表（目录扫描为异步），首屏先空列表渲染（一帧后刷新）。
    // 记录当前代次，旧异步返回时若代次已变则丢弃结果（见 refreshDownloadedIds）。
    final generation = _generationGuard.next();
    unawaited(refreshDownloadedIds(generation: generation));
    return state;
  }

  /// 重新扫描已下载模型并刷新 state。
  ///
  /// [generation] 为发起本次扫描时的构建代次（见 [_generation]）。若扫描期间
  /// state 被重置（登出）或 [build] 重建（重新登录）导致代次失效，则丢弃结果，
  /// 避免用过期的 `_aiEnabled` / `_defaultModelId` 覆盖新 state。
  Future<void> refreshDownloadedIds({int? generation}) async {
    try {
      final ids = await _storage.listDownloadedModelIds();
      // 代次护栏：仅当本次扫描仍属于当前构建时才写回 state。
      if (generation != null && _generationGuard.isStale(generation)) return;
      if (state case ModelProviderReady()) {
        state = ModelProviderReady(
          aiEnabled: _aiEnabled,
          defaultModelId: _defaultModelId,
          downloadedIds: ids,
        );
        _log.debug('已下载模型列表刷新: ${ids.length} 个 ($ids)');
      }
    } on AppException catch (e) {
      state = ModelProviderError(e.message);
    } on Object catch (e) {
      state = ModelProviderError(e.toString());
    }
  }

  /// 启用端侧 AI：持久化 ai_enabled_pref=true。
  Future<void> enableAi() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(_aiEnabledKey, true);
    _aiEnabled = true;
    _log.info('启用端侧 AI (ai_enabled=true)');
    state = ModelProviderReady(
      aiEnabled: true,
      defaultModelId: _defaultModelId,
      downloadedIds: _currentIds,
    );
  }

  /// 禁用端侧 AI：持久化 false 并强制卸载当前模型。
  Future<void> disableAi() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(_aiEnabledKey, false);
    _aiEnabled = false;
    _log.info('禁用端侧 AI (ai_enabled=false)，强制卸载模型');
    await _manager.forceUnload();
    state = ModelProviderReady(
      aiEnabled: false,
      defaultModelId: _defaultModelId,
      downloadedIds: _currentIds,
    );
  }

  /// 设定默认模型：写入 ai_model_config JSON（仅记录 id，不存绝对路径）。
  ///
  /// 同时热卸载当前 chat 槽，使下次生成按新默认模型重新加载——无需重启 App 即可
  /// 切换端侧模型（embedding 槽保持常驻，不受影响）。
  Future<void> setDefaultModel(String id) async {
    final prefs = ref.read(sharedPreferencesProvider);
    final config = <String, Object?>{
      'defaultModelId': id,
    };
    await prefs.setString(_configKey, jsonEncode(config));
    _defaultModelId = id;
    _log.info('设定默认模型: $id');
    // 热切换：卸载 chat 槽，下次生成按新默认模型重新加载。
    await _manager.unloadChat();
    if (state case ModelProviderReady()) {
      state = ModelProviderReady(
        aiEnabled: _aiEnabled,
        defaultModelId: id,
        downloadedIds: _currentIds,
      );
    }
  }

  /// 默认 chat 模型 id（无用户显式设定时采用）。
  ///
  /// 统一为 `qwen3`（Qwen2.5-1.5B-Instruct Q4_K_M）——llama.cpp 生态验证最充分、指令遵循最稳；
  /// 用户可在模型设置页「设为默认」切换其它已下载模型。原 RAM 路由默认
  /// `minicpm5`，但该 GGUF 为 base 预训练权重、缺指令微调，已将其改指向可用小模型，
  /// 故不再按 RAM 默认 minicpm5。
  static const String kDefaultModelId = 'qwen3';

  /// 解析默认模型 id：已设定则用之；否则返回 [kDefaultModelId]（qwen3）。
  Future<String> getDefaultModelId() async {
    if (_defaultModelId != null) return _defaultModelId!;
    return kDefaultModelId;
  }

  Map<String, dynamic>? _readConfig(SharedPreferences prefs) {
    final raw = prefs.getString(_configKey);
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } on Object {
      return null;
    }
  }
}

/// 模型管理 Provider（全局状态源）。
///
/// TODO(优化点): 当前为默认 autoDispose，进入 AI 助手入口每次点击都会重新
/// `build` 并 `await refreshDownloadedIds()` 列举模型目录（通常仅几~几十 ms，
/// 且已由入口显式 await 保证正确性，属刻意的简单正确）。若后续想省去重复列举，
/// 可在启动期（Splash）预触发一次扫描并为 provider 加 `keepAlive`，使
/// downloadedIds 跨页面重建缓存；但需注意 [ModelProvider.build] 当前会重置
/// 列表，配合 keepAlive 时需同步处理重建逻辑。
final modelProviderProvider =
    NotifierProvider<ModelProvider, ModelProviderState>(ModelProvider.new);

/// 聊天输入栏 AI 图标可用性：AI 已启用，且（本地推理时）已落盘至少一个
/// 非 embedding 模型。
///
/// 2026-09-01 云端放行：`activeLlmRuntimeProvider` 解析出云端
/// （specificCloud / adaptive）时不要求本地模型——否则配置云端但未下载 GGUF
/// 的用户 AI 图标熄灭，SmartReply / AI 助手入口均不可用（与两处 build 门槛
/// 的云端放行语义对齐）。未就绪（`.value == null`）视为本地（保守）。
///
/// 直接由 [modelProviderProvider] 派生的 memoized 值：
/// - 避免在 [ChatPage] 顶层 build 中每次聊天状态变更都遍历 downloadedIds；
/// - 把对模型状态的依赖收敛到输入栏子树（[ChatInputBar] 经 [Consumer] 局部
///   `ref.watch`），使模型下载/启用等变化只重建输入栏，而非整个 [ChatPage]。
///
/// 该值仅取决于全局模型配置，与具体会话无关，故用普通 [Provider] 而非 family。
/// downloadedIds 为文件事实源（含用户自带 GGUF），仅需排除 embedding 模型
/// （当前仅 `minilm_embed` 一种），不再限定 [kModelScopeModels]，使手动导入模型
/// 也能点亮 AI 入口。
final aiChatAvailableProvider = Provider<bool>((ref) {
  final ai = ref.watch(modelProviderProvider);
  if (ai is! ModelProviderReady) return false;
  if (!ai.aiEnabled) return false;
  final isCloud = ref.watch(activeLlmRuntimeProvider).value?.isLocal == false;
  if (isCloud) return true;
  return ai.downloadedIds.any((id) => id != 'minilm_embed');
});
