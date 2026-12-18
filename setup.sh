#!/bin/bash
# setup.sh — Personal Wiki 模板安装脚本（macOS / Linux）
#
# 用法（「终端」里跑）：
#   bash setup.sh
#
# 做的事（和 Windows 的 setup.ps1 一致）：
# 通用（所有用户）：
#   1. 问目标路径
#   2. 复制模板过去（除了 setup 脚本 / README.md / commands）
#   3. 批量替换占位符 {{WIKI_ROOT}} → 你选的路径
#   4. 生成 tools/config.json
#
# 仅 Claude Code 用户额外：
#   5. 把 commands/*.md 装到 ~/.claude/commands/（slash commands）
#   6. 在 ~/.claude/settings.json 追加 SessionEnd hook（先备份，不覆盖已有 hook）
#   7. 注册 macOS 每日定时任务（launchd，可选）
#
# 非 Claude Code 用户：跳过 5-7。
# 其实非 Claude Code 用户不跑这个脚本也行——把整个文件夹放到想放的位置，
# 用你的 AI 打开它就能用（见 README「路径 B」）。

set -e

TEMPLATE_DIR="$(cd "$(dirname "$0")" && pwd)"
LAUNCHD_LABEL="com.personal-wiki.sync-sessions"

c_cyan=$'\033[36m'; c_green=$'\033[32m'; c_yellow=$'\033[33m'; c_gray=$'\033[90m'; c_off=$'\033[0m'
say()  { printf '%s\n' "$1"; }
title() { printf '%s%s%s\n' "$c_yellow" "$1" "$c_off"; }
ok()   { printf '  %s✓ %s%s\n' "$c_green" "$1" "$c_off"; }
warn() { printf '  %s⚠ %s%s\n' "$c_yellow" "$1" "$c_off"; }
note() { printf '  %sⓘ %s%s\n' "$c_gray" "$1" "$c_off"; }

ask() {  # ask "提示" "默认值" → 结果放进 REPLY
    local prompt="$1" default="$2"
    if [ -n "$default" ]; then
        read -r -p "$prompt [默认 $default]: " REPLY || true
        if [ -z "$REPLY" ]; then REPLY="$default"; fi
    else
        read -r -p "$prompt: " REPLY || true
    fi
    return 0
}

confirm() {  # confirm "提示" → 返回 0 表示 yes
    local reply
    read -r -p "$1 (y/n): " reply || true
    case "$reply" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

clean_path() {  # 去掉首尾引号和结尾斜杠，展开开头的 ~
    local p="$1"
    p="${p%\"}"; p="${p#\"}"; p="${p%\'}"; p="${p#\'}"
    case "$p" in "~") p="$HOME" ;; "~/"*) p="$HOME/${p#\~/}" ;; esac
    while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p="${p%/}"; done
    printf '%s' "$p"
}

say ""
say "${c_cyan}================================${c_off}"
say "${c_cyan}  Personal Wiki 安装向导${c_off}"
say "${c_cyan}  (跨 Agent 通用第二大脑模板)${c_off}"
say "${c_cyan}================================${c_off}"
say ""

# ------------------------------------------------------------
# Step 0: 预检
# ------------------------------------------------------------
title "预检环境..."

if ! command -v perl >/dev/null 2>&1; then
    say "找不到 perl（macOS 自带）。请先装好再跑。"
    exit 1
fi

# macOS 没装「命令行开发者工具」时 /usr/bin/python3 只是个占位符，一跑就弹安装窗口——当作没装
PY="$(command -v python3 || true)"
if [ "$PY" = "/usr/bin/python3" ] && [ "$(uname)" = "Darwin" ] && ! xcode-select -p >/dev/null 2>&1; then
    PY=""
fi
if [ -n "$PY" ]; then
    ok "$("$PY" --version 2>&1)（$PY）"
else
    warn "找不到 python3。健康检查 / 脱敏扫描 / Claude Code 自动归档需要它"
    say "    装法：终端里跑 xcode-select --install（苹果官方工具，自带 python3）"
    confirm "继续安装？（wiki 主体仍可用）" || exit 1
fi

CLAUDE_BIN="$(command -v claude || true)"
if [ -n "$CLAUDE_BIN" ]; then
    ok "Claude Code CLI 已安装"
else
    note "未检测到 Claude Code CLI（这没问题）"
fi
say ""

# ------------------------------------------------------------
# Step 0.5: Agent 类型选择
# ------------------------------------------------------------
title "你主要用哪个 AI agent 配合这个 wiki？"
say "  1. Claude Code（slash commands + 会话结束自动归档 + 每日同步）"
say "  2. 其他（WorkBuddy / OpenClaw / Hermes / Cursor / Codex / 网页 AI）—— 只装文件，不装自动化"
say ""

if [ -n "$CLAUDE_BIN" ]; then agent_default="1"; else agent_default="2"; fi
ask "选择 (1/2)" "$agent_default"
INSTALL_CLAUDE=0
if [ "$REPLY" = "1" ]; then INSTALL_CLAUDE=1; fi

if [ "$INSTALL_CLAUDE" = "1" ] && [ -z "$CLAUDE_BIN" ]; then
    say ""
    warn "你选了 Claude Code 但没检测到 CLI。"
    say "    自动化部分会装上但不能用，直到你装好 Claude Code。"
    confirm "继续？" || exit 1
fi
say ""

# ------------------------------------------------------------
# Step 1: 问目标路径
# ------------------------------------------------------------
ask "把 wiki 装到哪个目录？" "$HOME/my-wiki"
TARGET="$(clean_path "$REPLY")"
case "$TARGET" in /*) ;; *) TARGET="$PWD/$TARGET" ;; esac

if [ "$TARGET" = "$TEMPLATE_DIR" ]; then
    say "目标目录不能是模板目录本身。换一个位置再跑。"
    exit 1
fi

if [ -d "$TARGET" ] && [ -n "$(ls -A "$TARGET" 2>/dev/null)" ]; then
    warn "$TARGET 已存在且非空"
    confirm "继续？会合并到现有目录，可能覆盖同名文件" || exit 1
fi

PROJECTS_PARENT=""
if [ "$INSTALL_CLAUDE" = "1" ]; then
    ask "你的项目一般放在哪个父目录？（用于自动识别项目名，可选，回车跳过）" ""
    if [ -n "$REPLY" ]; then PROJECTS_PARENT="$(clean_path "$REPLY")"; fi
fi
say ""

# ------------------------------------------------------------
# Step 2: 复制模板 + 替换占位符
# ------------------------------------------------------------
title "复制模板到 $TARGET ..."
mkdir -p "$TARGET"

for item in "$TEMPLATE_DIR"/* "$TEMPLATE_DIR"/.[!.]*; do
    [ -e "$item" ] || continue
    name="$(basename "$item")"
    case "$name" in
        setup.ps1|setup.sh|README.md|commands|.git|.DS_Store) continue ;;
    esac
    cp -R "$item" "$TARGET/"
done

mkdir -p "$TARGET/raw/daily-logs" "$TARGET/tools/logs"

export WIKI_ROOT_VALUE="$TARGET"
find "$TARGET" -name "*.md" -type f -not -path "*/raw/*" -print0 \
    | xargs -0 perl -pi -e 's/\{\{WIKI_ROOT\}\}/$ENV{WIKI_ROOT_VALUE}/g'
ok "模板复制完成"

# ------------------------------------------------------------
# Step 3: 生成 tools/config.json
# ------------------------------------------------------------
CONFIG_PATH="$TARGET/tools/config.json"
CFG_WIKI_ROOT="$TARGET" CFG_CLAUDE_DIR="$HOME/.claude/projects" CFG_PARENT="$PROJECTS_PARENT" \
perl -MJSON::PP -e '
    my %c = (wiki_root => $ENV{CFG_WIKI_ROOT}, claude_projects_dir => $ENV{CFG_CLAUDE_DIR});
    $c{projects_parent_dir} = $ENV{CFG_PARENT} if length $ENV{CFG_PARENT};
    utf8::decode($_) for values %c;
    print JSON::PP->new->utf8->pretty->canonical->encode(\%c);
' > "$CONFIG_PATH"
ok "config.json 写入 $CONFIG_PATH"

# ------------------------------------------------------------
# Step 4-6: Claude Code 自动化（仅 Claude Code 用户）
# ------------------------------------------------------------
if [ "$INSTALL_CLAUDE" = "1" ]; then

    # Step 4: 装 slash commands
    COMMANDS_DST="$HOME/.claude/commands"
    mkdir -p "$COMMANDS_DST"
    say ""
    title "装 slash commands 到 $COMMANDS_DST ..."
    for src in "$TEMPLATE_DIR"/commands/*.md; do
        name="$(basename "$src")"
        dst="$COMMANDS_DST/$name"
        if [ -e "$dst" ]; then
            warn "已存在：$name"
            if ! confirm "  覆盖 $name？"; then
                say "    跳过"
                continue
            fi
        fi
        perl -pe 's/\{\{WIKI_ROOT\}\}/$ENV{WIKI_ROOT_VALUE}/g' "$src" > "$dst"
        ok "$name"
    done

    chmod +x "$TARGET/tools/optional-claude-code/"*.sh 2>/dev/null || true

    if [ -z "$PY" ]; then
        say ""
        warn "没有 python3，跳过「会话结束自动归档」和「每日同步」。装好 python3 后重跑本脚本即可补上。"
    else
        # Step 5: 注册 SessionEnd hook（追加，不覆盖已有 hook）
        say ""
        title "注册 SessionEnd hook..."
        SETTINGS_PATH="$HOME/.claude/settings.json"
        HOOK_CMD="/bin/bash \"$TARGET/tools/optional-claude-code/extract_session.sh\""
        if [ -f "$SETTINGS_PATH" ]; then
            cp "$SETTINGS_PATH" "$SETTINGS_PATH.bak-wiki-$(date '+%Y%m%d-%H%M%S')"
        fi
        if SETTINGS_PATH="$SETTINGS_PATH" HOOK_CMD="$HOOK_CMD" "$PY" - <<'PYEOF'
import json, os, sys
path, cmd = os.environ["SETTINGS_PATH"], os.environ["HOOK_CMD"]
settings = {}
if os.path.exists(path):
    try:
        with open(path, encoding="utf-8") as f:
            settings = json.load(f)
    except Exception as e:
        print(f"    settings.json 不是合法 JSON，没有改动它：{e}")
        sys.exit(2)
    if not isinstance(settings, dict):
        print("    settings.json 结构不认识，没有改动它")
        sys.exit(2)
hooks = settings.setdefault("hooks", {})
entries = hooks.setdefault("SessionEnd", [])
already = any(
    h.get("command") == cmd
    for e in entries if isinstance(e, dict)
    for h in e.get("hooks", []) if isinstance(h, dict)
)
if not already:
    entries.append({"matcher": "*", "hooks": [{"type": "command", "command": cmd, "timeout": 30}]})
    with open(path, "w", encoding="utf-8") as f:
        json.dump(settings, f, ensure_ascii=False, indent=2)
        f.write("\n")
PYEOF
        then
            ok "hook 注册到 $SETTINGS_PATH（原文件已备份为 settings.json.bak-wiki-*）"
        else
            warn "hook 没装上（见上面的说明）。其他部分不受影响。"
        fi

        # Step 6: 注册每日定时任务（可选，仅 macOS）
        say ""
        if [ "$(uname)" = "Darwin" ]; then
            case "$TARGET" in
                "$HOME/Documents"*|"$HOME/Desktop"*|"$HOME/Downloads"*)
                    note "提示：wiki 放在「文稿 / 桌面 / 下载」里时，macOS 可能拦住后台定时任务读写。"
                    note "      定时任务不工作的话，把 wiki 挪到 ~/my-wiki 这类位置重装。"
                    ;;
            esac
            if confirm "注册每日 03:15 自动归档 session 的定时任务？（电脑当时在睡眠，会在唤醒后补跑）"; then
                PLIST_DIR="$HOME/Library/LaunchAgents"
                PLIST_PATH="$PLIST_DIR/$LAUNCHD_LABEL.plist"
                mkdir -p "$PLIST_DIR"
                PL_LABEL="$LAUNCHD_LABEL" \
                PL_SCRIPT="$TARGET/tools/optional-claude-code/sync_sessions.sh" \
                PL_PATH="$(dirname "$PY"):/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
                PL_LOG="$TARGET/tools/logs/launchd_sync.log" \
                PL_CWD="$TARGET" \
                "$PY" - > "$PLIST_PATH" <<'PYEOF'
import os, plistlib, sys
e = os.environ
plistlib.dump({
    "Label": e["PL_LABEL"],
    "ProgramArguments": ["/bin/bash", e["PL_SCRIPT"]],
    "StartCalendarInterval": {"Hour": 3, "Minute": 15},
    "EnvironmentVariables": {"PATH": e["PL_PATH"], "LANG": "en_US.UTF-8",
                             "PYTHONIOENCODING": "utf-8", "PYTHONUTF8": "1"},
    "WorkingDirectory": e["PL_CWD"],
    "StandardOutPath": e["PL_LOG"],
    "StandardErrorPath": e["PL_LOG"],
    "ProcessType": "Background",
}, sys.stdout.buffer)
PYEOF
                launchctl bootout "gui/$(id -u)/$LAUNCHD_LABEL" >/dev/null 2>&1 || true
                if launchctl bootstrap "gui/$(id -u)" "$PLIST_PATH" 2>/dev/null; then
                    ok "定时任务 $LAUNCHD_LABEL 注册成功（每天 03:15）"
                else
                    warn "定时任务注册失败。可以手动跑：bash \"$TARGET/tools/optional-claude-code/sync_sessions.sh\""
                fi
            fi
        else
            note "非 macOS：每日同步请自己加 cron，命令是 bash \"$TARGET/tools/optional-claude-code/sync_sessions.sh\""
        fi
    fi

else
    say ""
    note "跳过 Claude Code 自动化（slash commands / SessionEnd hook / 定时任务）"
    note "这些只对 Claude Code 用户有意义。"
    note "你的 agent 应该会自动加载 $TARGET/AGENTS.md 作为工作规则。"
fi

# ------------------------------------------------------------
# 收尾
# ------------------------------------------------------------
say ""
say "${c_cyan}================================${c_off}"
say "${c_green}  安装完成！${c_off}"
say "${c_cyan}================================${c_off}"
say ""
say "下一步："
say "  1. 用你的 AI 打开 $TARGET 这个文件夹"
say "  2. 把模板里 prompts/first-time.md 的那段话整段发给它（已复制到 $TARGET/prompts/first-time.md）"
say "     它会问你 5 个问题，然后自动填好你的画像和第一个项目页，约 20 分钟"
say "  3. （可选）装 Obsidian，Open folder as vault → $TARGET，能看到知识图谱"
if [ "$INSTALL_CLAUDE" = "1" ]; then
    say "  4. 重启 Claude Code 让 slash commands 加载"
fi
say ""
say "提醒：raw/ 目录和 wiki 里的内容只留在你自己电脑上。别把含客户 / 患者信息的内容传到公开的地方。"
say ""
say "有问题看 README.md。"
