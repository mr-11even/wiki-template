"""
_config.py — 所有脚本共用的配置加载器

读 config.json（在 tools/ 同级），返回绝对路径 Path。
setup.ps1（Windows）/ setup.sh（Mac）会生成 config.json。

没有 config.json 也能用：默认把 tools/ 的上一级当作 wiki 根目录。
所以"解压后直接用、不跑安装脚本"的用户，lint / redact 两个工具照样能跑。
"""

from __future__ import annotations

import json
import os
from pathlib import Path

_TOOLS_DIR = Path(__file__).resolve().parent
_CONFIG_PATH = _TOOLS_DIR / "config.json"


def load_config() -> dict:
    if not _CONFIG_PATH.exists():
        return {}
    with open(_CONFIG_PATH, encoding="utf-8") as f:
        return json.load(f)


def wiki_root() -> Path:
    """返回 wiki 根目录（包含 wiki/ raw/ tools/ 的那个）"""
    p = load_config().get("wiki_root")
    if p:
        return Path(os.path.expanduser(p))
    return _TOOLS_DIR.parent


def claude_projects_dir() -> Path:
    """Claude Code 的 session jsonl 所在根目录"""
    p = load_config().get("claude_projects_dir")
    if p:
        return Path(os.path.expanduser(p))
    return Path(os.path.expanduser("~/.claude/projects"))
