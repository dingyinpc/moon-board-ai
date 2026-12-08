#!/usr/bin/env python3
"""
moon-board-ai | MoonBit Hydrogen 动态攻杀三棋引擎适配器 (MIT License)

核心棋规、PVS+Aspiration+LMR+History 搜索、动态开局库与五子棋深层 VCF 绝杀求解器
已全部由纯 MoonBit 原生实现（`search/alphabeta/`、`games/*/`）。
本文件作为极薄适配器（~105 行），直接复用 `gemini_4_neon_bot` 的 MoonBit 通信桥接并切换为
`"hydrogen"` 动态战术配置，实现与 `"neon"` 的双 MoonBit 风格对抗。
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gemini_4_neon_bot as _bridge  # noqa: E402

PROFILE = "hydrogen"
ENGINE_NAME = "MoonBit-Hydrogen-Flagship"


def choose_move(state: dict) -> dict:
    """Web Studio entry point — runs MoonBit native engine with `"hydrogen"` profile."""
    _bridge.PROFILE = PROFILE
    _bridge.ENGINE_NAME = ENGINE_NAME
    return _bridge.choose_move(state)


if __name__ == "__main__":
    _bridge.PROFILE = PROFILE
    _bridge.ENGINE_NAME = ENGINE_NAME
    _bridge._run_cli()
