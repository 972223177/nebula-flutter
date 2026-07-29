// This is a generated file - do not edit.
//
// Generated from nebula/envelope.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// 通信方向枚举
/// 双重心跳策略（D-27）：
/// - 传输层：gRPC keepalive（HTTP/2 PING/PONG）快速检测 TCP 断开 — 解决"连接是否存活"问题
/// - 业务层：应用层 PING/PONG（Direction 枚举值）检测 NAT/代理导致的半开连接 — 解决"服务是否健康"问题
///   应用层 PING 与业务消息走在同一数据通道上，端到端真实状态检测
/// 两者分工：gRPC keepalive 只说明 HTTP/2 帧层面连接通，不代表服务端应用层能正常处理请求；
/// 应用层 PING 说明整个请求链路（Dispatcher + Handler）正常工作。
///
/// 应用层 PING/PONG 语义（D-29, D-32, D-57）：
/// - Direction.PING 是【客户端主心跳】：在 ChatService.onNext 阶段直接路由、绕过 Dispatcher/认证，
///   服务端回 Direction.PONG 并刷新在线 TTL（保活）。客户端用 PONG 原样带回的 request_id 与发出的 PING 配对，
///   判定连接可用；超时（建议 10~15s，对等服务端 keepAliveTimeout 10s 量级）未收到配对 PONG 则触发重连。
/// - 发送频率：客户端 30~60s（含 Jitter，D-32 防惊群）发送一次；服务端 90s 无 PING 则断开连接。
/// - 与业务 method "system/ping"（见 Request.method）的区别：本值绕过 Dispatcher/认证、刷新 TTL，用于保活；
///   system/ping 走完整业务管道、跳过认证但不刷新 TTL，仅作业务链路级探针 / 诊断端点，不用于客户端保活。
class Direction extends $pb.ProtobufEnum {
  static const Direction DIRECTION_UNSPECIFIED =
      Direction._(0, _omitEnumNames ? '' : 'DIRECTION_UNSPECIFIED');
  static const Direction REQUEST =
      Direction._(1, _omitEnumNames ? '' : 'REQUEST');
  static const Direction RESPONSE =
      Direction._(2, _omitEnumNames ? '' : 'RESPONSE');
  static const Direction PUSH = Direction._(3, _omitEnumNames ? '' : 'PUSH');
  static const Direction PING = Direction._(4, _omitEnumNames ? '' : 'PING');
  static const Direction PONG = Direction._(5, _omitEnumNames ? '' : 'PONG');

  static const $core.List<Direction> values = <Direction>[
    DIRECTION_UNSPECIFIED,
    REQUEST,
    RESPONSE,
    PUSH,
    PING,
    PONG,
  ];

  static final $core.List<Direction?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 5);
  static Direction? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const Direction._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
