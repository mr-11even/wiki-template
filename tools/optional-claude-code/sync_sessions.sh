#!/bin/bash
# sync_sessions.sh — 每日归档 Claude Code 会话（Mac / Linux，对应 Windows 的 sync_sessions.ps1）
# 由 launchd 定时任务调用（setup.sh 可代为注册），也可以手动跑：
#   bash tools/optional-claude-code/sync_sessions.sh

DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_DIR="$DIR/../logs"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/sync_$(date '+%Y-%m').log"

PY="$(command -v python3)"

{
    echo ""
    echo "========================================"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] sync started"
    if [ -z "$PY" ]; then
        echo "python3 not found"
    else
        PYTHONIOENCODING=utf-8 PYTHONUTF8=1 "$PY" "$DIR/sync_sessions.py" "$@" 2>&1
    fi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] sync finished"
} >> "$LOG_FILE"
