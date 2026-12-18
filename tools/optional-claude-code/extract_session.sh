#!/bin/bash
# extract_session.sh — SessionEnd hook 的 Mac / Linux 包装（对应 Windows 的 extract_session.ps1）
#
# Claude Code 会话结束时调用：从 stdin 读 JSON（含 session_id + cwd），
# 后台启动 extract_session.py 提炼摘要，自己立即退出，不拖慢 Claude Code 关闭。
# 全程写日志到 tools/logs/hook_trigger.log，任何失败都静默退出 0。

DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_DIR="$DIR/../logs"
mkdir -p "$LOG_DIR" 2>/dev/null
HOOK_LOG="$LOG_DIR/hook_trigger.log"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$HOOK_LOG" 2>/dev/null; }

log "hook invoked"

PY="$(command -v python3)"
if [ -z "$PY" ]; then
    log "python3 not found, exit"
    exit 0
fi

RAW="$(cat)"
if [ -z "$RAW" ]; then
    log "empty stdin, exit"
    exit 0
fi

# 用 python 解析 JSON，输出两行：session_id / cwd
PARSED="$(printf '%s' "$RAW" | "$PY" -c '
import json, sys
try:
    d = json.load(sys.stdin)
    print(d.get("session_id") or "")
    print(d.get("cwd") or "")
except Exception:
    pass
' 2>/dev/null)"

SESSION_ID="$(printf '%s\n' "$PARSED" | sed -n 1p)"
CWD="$(printf '%s\n' "$PARSED" | sed -n 2p)"

if [ -z "$SESSION_ID" ] || [ -z "$CWD" ]; then
    log "missing session_id or cwd, skip"
    exit 0
fi
log "session_id=$SESSION_ID cwd=$CWD"

export PYTHONIOENCODING=utf-8
export PYTHONUTF8=1

nohup "$PY" "$DIR/extract_session.py" "$SESSION_ID" "$CWD" \
    > "$LOG_DIR/extract_py_stdout.log" 2> "$LOG_DIR/extract_py_stderr.log" < /dev/null &
log "python spawned pid=$!"

exit 0
