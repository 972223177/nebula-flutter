#!/bin/bash
# sqlite3 native dylib — 解决 flutter test GitHub Release 被墙
# ============================================================
# 使用方式:
#   每次 flutter clean 后执行一次:
#     bash tools/download_sqlite3_dylib.sh
#   或者直接跑 flutter test（首次会尝试从 GitHub 下载,设置了代理就能过）
#
# 原理:
#   sqlite3 包 PrecompiledFromGithubAssets 从 GitHub Releases 下载
#   预编译 libsqlite3.dylib,第一次 flutter test 成功后缓存到
#   .dart_tool/hooks_runner/shared/sqlite3/build/download-* 目录,
#   后续不复下载。只有 flutter clean 才会清缓存。
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CACHE="$HOME/.cache/nebula/sqlite3"
mkdir -p "$CACHE"

DYLIB="libsqlite3.arm64.macos.dylib"
VERSION="3.3.3"
URL="https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-${VERSION}/${DYLIB}"

echo ">>> sqlite3 dylib v${VERSION}"

# 1) 如果 ~/.cache/nebula 已有,直接复制到 hooks_runner
if [ -f "$CACHE/$DYLIB" ]; then
  echo ">>> 本地缓存命中: $CACHE/$DYLIB"
else
  echo ">>> 下载 dylib..."
  for proxy in \
    "https://ghproxy.net/$URL" \
    "https://ghproxy.com/$URL" \
    "$URL"; do
    if curl -fSL --connect-timeout 10 --max-time 300 -o "$CACHE/$DYLIB" "$proxy" 2>/dev/null; then
      size=$(wc -c < "$CACHE/$DYLIB" | tr -d ' ')
      if [ "$size" -gt 1000000 ]; then
        echo ">>> 下载成功 ($size bytes)"
        break
      fi
    fi
  done
fi

if [ ! -f "$CACHE/$DYLIB" ]; then
  echo ">>> 所有镜像均失败。请手动下载到 $CACHE/$DYLIB"
  echo ">>> URL: $URL"
  exit 1
fi

# 2) 预填到 hooks_runner 缓存目录
HOOK_DIR="$SCRIPT_DIR/.dart_tool/hooks_runner/shared/sqlite3/build"
mkdir -p "$HOOK_DIR/download-local"
cp "$CACHE/$DYLIB" "$HOOK_DIR/download-local/$DYLIB"
echo ">>> 已同步到 $HOOK_DIR/download-local/$DYLIB"
echo ">>> 完成。现在可以正常执行 flutter test"
