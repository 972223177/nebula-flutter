#!/bin/bash
# 便捷脚本：export sqlite 本地二进制变量后 flutter run（debug），
# 规避 flutter native assets 构建时从 GitHub 下载 sqlite 的网络问题。
export NEBULA_SQLITE_LOCAL_DIR=/Users/linyu/.nebula_sqlite_binaries
exec flutter run -d macos --debug "$@"
