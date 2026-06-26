#!/bin/bash
# 下载 sqlite3 3.3.3 所有平台预编译二进制到本地目录
# 用途：让 sqlite3 build hook 跳过 GitHub 下载（网络环境差时）
set -e

TARGET_DIR="${1:-$HOME/.nebula_sqlite_binaries}"
RELEASE_TAG="sqlite3-3.3.3"
PROXY="https://gh-proxy.com/https://github.com"

mkdir -p "$TARGET_DIR"
cd "$TARGET_DIR"

# 从 hook 中获取所有文件名清单
FILES=(
    "libsqlite3.arm.android.so"
    "libsqlite3.arm64.android.so"
    "libsqlite3.ia32.android.so"
    "libsqlite3.x64.android.so"
    "libsqlite3.arm.linux.so"
    "libsqlite3.arm64.linux.so"
    "libsqlite3.ia32.linux.so"
    "libsqlite3.x64.linux.so"
    "libsqlite3.riscv64.linux.so"
    "libsqlite3.arm64.ios.dylib"
    "libsqlite3.arm64.ios_sim.dylib"
    "libsqlite3.x64.ios_sim.dylib"
    "libsqlite3.arm64.macos.dylib"
    "libsqlite3.x64.macos.dylib"
)

for f in "${FILES[@]}"; do
    if [ -f "$f" ]; then
        echo "✓ 已存在: $f"
        continue
    fi
    echo "↓ 下载: $f"
    if curl -fsSL --max-time 120 -o "$f" \
        "$PROXY/simolus3/sqlite3.dart/releases/download/$RELEASE_TAG/$f"; then
        echo "  ✓ 完成: $(ls -la $f | awk '{print $5}') bytes"
    else
        echo "  ✗ 失败: $f"
    fi
done

echo ""
echo "下载完成。文件清单："
ls -la "$TARGET_DIR"
