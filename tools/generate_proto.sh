#!/bin/bash
# ============================================================
# 从 nebula_server/proto 源文件生成 Dart Protocol 类
# ============================================================
# 用法: bash tools/generate_proto.sh
#
# 前置条件:
#   - protoc (protobuf 编译器) 已安装
#   - protoc-gen-dart 插件已安装 (dart pub global activate protoc_plugin)
#
# 将 proto 源文件编译为 Dart 代码，输出到 lib/generated/
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# Proto 源文件目录（nebula_server 的 proto 模块）
PROTO_SRC_DIR="/Users/linyu/project/personal/Nebula/nebula_server/proto/src/main/proto"

# Dart 输出目录
DART_OUT_DIR="$PROJECT_DIR/lib/generated"

# 确保输出目录存在
mkdir -p "$DART_OUT_DIR"

# 检查 protoc 是否可用
if ! command -v protoc &> /dev/null; then
    echo "错误: protoc 未安装。请先安装 protobuf 编译器。"
    echo "  brew install protobuf"
    exit 1
fi

# 检查 protoc-gen-dart 插件
PROTOC_GEN_DART="$HOME/.pub-cache/bin/protoc-gen-dart"
if [ ! -f "$PROTOC_GEN_DART" ]; then
    echo "安装 protoc-gen-dart 插件..."
    dart pub global activate protoc_plugin
fi

echo "正在生成 Dart 代码..."
echo "  Proto 源目录: $PROTO_SRC_DIR"
echo "  输出目录:     $DART_OUT_DIR"

protoc --plugin="protoc-gen-dart=$PROTOC_GEN_DART" --dart_out="$DART_OUT_DIR" \
  -I"$PROTO_SRC_DIR" \
  -I"$PROTO_SRC_DIR/nebula" \
  "$PROTO_SRC_DIR/nebula/envelope.proto" \
  "$PROTO_SRC_DIR/nebula/message_type.proto" \
  "$PROTO_SRC_DIR/nebula/user/user.proto" \
  "$PROTO_SRC_DIR/nebula/chat/chat.proto" \
  "$PROTO_SRC_DIR/nebula/common/common.proto" \
  "$PROTO_SRC_DIR/nebula/friend/friend.proto" \
  "$PROTO_SRC_DIR/nebula/message/message.proto" \
  "$PROTO_SRC_DIR/nebula/conversation/conversation.proto" \
  "$PROTO_SRC_DIR/nebula/auth/auth.proto" \
  "$PROTO_SRC_DIR/nebula/group/group.proto" \
  "$PROTO_SRC_DIR/nebula/admin.proto" \
  "$PROTO_SRC_DIR/nebula/sensitiveword/sensitive_word.proto" \
  "$PROTO_SRC_DIR/nebula/external/external_service.proto" \
  "$PROTO_SRC_DIR/nebula/external/skill_manifest.proto"

echo ""
echo "生成完成！ Dart 文件已输出到: $DART_OUT_DIR"
ls -la "$DART_OUT_DIR"/*.dart 2>/dev/null | awk '{print "  " $NF}' || echo "  (无 .dart 文件生成)"
