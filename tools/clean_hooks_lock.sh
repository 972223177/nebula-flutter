#!/bin/bash
# 清理 native assets build hook 遗留锁 + 残留进程 + 半途下载的 tmp 文件
#
# 背景：sqlite3 / llamadart / objective_c 等 package 的 build hook 在构建阶段
# 持有 .dart_tool/hooks_runner/**/.lock（OS flock）。若持锁进程因下载卡死而
# 未退出，锁会一直被占用，后续所有 flutter test / flutter run 都会在
# runUnderDirectoryLock 里空转直到 300s 超时抛 "Could not acquire the lock"。
#
# 手动删 .lock 文件在 OS 层不彻底（inode 分离，持锁进程仍占旧 fd）；
# 正确做法是【先杀残留持锁进程】再删文件。
#
# 用法：bash tools/clean_hooks_lock.sh
#   交互确认后才动手，避免误杀正在运行的 flutter build/test。
set -u

WORKSPACE="$(cd "$(dirname "$0")/.." && pwd)"
LOCK_DIR="$WORKSPACE/.dart_tool/hooks_runner"

echo "工作区: $WORKSPACE"

# ─── 1. 找出持有 hooks_runner 锁的进程 ───
# 注意：不用 glob（bash 的 ** 不递归且默认不匹配隐藏目录 .dart_tool），
# 必须用 find 收集全部 .lock 路径再逐个 lsof，否则会误判"无进程持有锁"。
echo ""
echo "=== [1/4] 查找持有 hook 锁的进程 ==="
LOCKED_PIDS=""
if [ -d "$LOCK_DIR" ]; then
    for lock in $(find "$LOCK_DIR" -name ".lock" 2>/dev/null); do
        pids="$(lsof -t "$lock" 2>/dev/null || true)"
        [ -n "$pids" ] && LOCKED_PIDS="$(printf '%s\n%s' "$LOCKED_PIDS" "$pids")"
    done
    LOCKED_PIDS="$(printf '%s' "$LOCKED_PIDS" | sed '/^$/d' | sort -u)"
fi
if [ -z "$LOCKED_PIDS" ]; then
    echo "  ✓ 无进程持有锁"
else
    echo "  发现持有锁的进程："
    for pid in $LOCKED_PIDS; do
        echo "    PID $pid : $(ps -o command= -p "$pid" 2>/dev/null || echo '已退出')"
    done
    echo ""
    echo "  ⚠ 以下进程将被终止（若它们在跑你需要的 flutter build/test，请先 Ctrl-C 本脚本）："
    for pid in $LOCKED_PIDS; do
        echo "    - PID $pid"
    done
    echo ""
    read -r -p "  确认杀掉以上进程并继续? [y/N] " ans
    case "$ans" in
        y|Y|yes|YES)
            for pid in $LOCKED_PIDS; do
                kill "$pid" 2>/dev/null && echo "    ✓ 已杀 PID $pid" || echo "    ✗ 无法杀 PID $pid"
            done
            sleep 1
            ;;
        *)
            echo "  已取消，不杀任何进程。"
            exit 1
            ;;
    esac
fi

# ─── 2. 删除遗留 .lock 文件 ───
echo ""
echo "=== [2/4] 删除遗留 .lock 文件 ==="
if [ -d "$LOCK_DIR" ]; then
    find "$LOCK_DIR" -name ".lock" -delete -print 2>/dev/null | sed 's/^/    删除: /'
    [ -z "$(find "$LOCK_DIR" -name '.lock' 2>/dev/null)" ] && echo "  ✓ 已全部清理" || echo "  ⚠ 仍有残留"
else
    echo "  ✓ 无 $LOCK_DIR（无 hook 锁需要清理）"
fi

# ─── 3. 删除半途下载的 .tmp 临时文件 ───
echo ""
echo "=== [3/4] 删除半途下载的 .tmp 临时文件 ==="
if [ -d "$LOCK_DIR" ]; then
    TMP_COUNT="$(find "$LOCK_DIR" -name "*.tmp" 2>/dev/null | wc -l | tr -d ' ')"
    if [ "$TMP_COUNT" -eq 0 ]; then
        echo "  ✓ 无半途下载的 .tmp 文件"
    else
        find "$LOCK_DIR" -name "*.tmp" -delete -print 2>/dev/null | sed 's/^/    删除: /'
    fi
else
    echo "  ✓ 无 $LOCK_DIR"
fi

# ─── 4. 提示根因与预防 ───
echo ""
echo "=== [4/4] 完成 ==="
echo "  锁已清理。现在可以重新运行 flutter test / flutter run。"
echo ""
echo "  💡 根治提示（避免反复卡死）："
echo "    - 确保本地 sqlite 二进制目录 + 环境变量已就绪："
echo "        export NEBULA_SQLITE_LOCAL_DIR=~/.nebula_sqlite_binaries"
echo "        可把它写进 ~/.zshrc 持久化，否则每个新 shell 都要手动带。"
echo "    - 本地二进制缺失时先跑: bash tools/download_sqlite_binaries.sh"
echo "    - 避免并发跑多个 flutter build/test（hooks 锁会互相等待）。"
