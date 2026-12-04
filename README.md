# moon-board-ai

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**`dingyinpc/moon-board-ai`** 是一个用 **MoonBit** 编写的**游戏无关（Game-Agnostic）通用棋类博弈 AI 搜索引擎、游戏开发 SDK 与多算法自动评测竞技场**。

核心搜索层、SDK 与 Arena 层采用纯 MoonBit 零外部依赖设计。任意双人零和回合制棋类只需实现统一的 `@core.BoardGame` / `@core.EvaluatableGame` Trait，即可直接解锁四大搜索算法、4 档难度预设、悔棋/重做、Top-K 可解释走法提示、多算法自动竞技场、UCI/UCCI 协议以及浏览器零构建可视化对弈。

---

## 核心特性一览

### 1. 统一 Trait 抽象与四大搜索算法
- **`core/`**：定义 `BoardGame`、`EvaluatableGame`、紧凑整数 `Action`、`SearchResult / SearchStats / ScoredMove` 以及跨后端确定性 `Rng`（XorShift64*）。
- **`search/tt/`**：通用确定性 `ZobristTable` 与深度优先替换固定容量置换表 `TranspositionTable`（含将杀分 ply 归一化）。
- **`search/alphabeta/`**：Negamax + Alpha-Beta 剪枝 + 迭代加深（Iterative Deepening）+ 静态搜索（Quiescence Search）+ 置换表 + MVV-LVA / Killer 走法排序 + **Multi-PV Top-K 精确评分与主变路径（PV）提取**。
- **`search/mcts/`**：确定性 UCT 蒙特卡洛树搜索，无需手写启发式评估也可搜索任意 `BoardGame`，输出根节点访问量分布与胜率估计。
- **`search/baselines/`**：1 层启发式 `Greedy`（支持可控噪声模拟新手失误）、确定性 `Random` 基准与统一 `EngineKind` 四引擎调度器。

### 2. 游戏开发 SDK 与自动竞技场
- **`sdk/`**：内置 4 档难度预设（`Beginner / Intermediate / Hard / Master`）与 `GameSession[G]`（合法走法校验、单步 `undo`/`redo`、人机双步 `undo_turn`、重复局面统计与 Top-K `hint`）。
- **`arena/`**：多算法自动互打竞技场，支持自动交换先后手、全循环赛（Round-Robin）、先手胜率统计、平均每步节点数、Elo 差估算以及 Markdown / JSON 报表一键导出。

### 3. 三大棋类 + UCI / UCCI 协议 + 浏览器可视化对战台
- **国际象棋（`games/chess/` + `protocol/uci/`）**：复用社区位棋盘核心 [`L76148/moonchess`](https://github.com/L76148/moonchess)（Apache-2.0），补齐 FIDE 完整和棋裁决（逼和、50 步、三次重复、子力不足）、中残局平滑插值子力位置表（Tapered PST）、双象加分、MVV-LVA 与静态搜索，支持标准 **FEN** 导入导出与轻量 **UCI** 协议。
- **中国象棋（`games/xiangqi/` + `protocol/ucci/`）**：复用社区象棋规则库 [`wbgxiaosu/xiangqi`](https://github.com/wbgxiaosu/xiangqi)（Apache-2.0），提供 90×14 增量 Zobrist 哈希、**长将判负（`长将`）与困毙判负**裁决、中英文纵线记谱双向解析（如 `"炮二平五"` / `"h2e2"`）、9×10 子力位置表评估与轻量 **UCCI** 协议。
- **五子棋（`games/gomoku/`，纯自研）**：支持 `9×9 ~ 15×15` 可配置棋盘、增量 Zobrist 哈希、局部邻域候选剪枝、四方向棋型评估（连五/活四/冲四/活三/眠三/活二）与急所排序。
- **浏览器可视化 Python 对弈工坊（`bridge/web/` + `web/` + `tools/web_studio.py`）**：利用 MoonBit `foreign_library` 编译为单文件 ES Module，零前端构建依赖即可在浏览器内切换三款棋；支持**一键导入内置 Python 示例脚本或直接拖入任意 `.py` 脚本**（自动识别 `def choose_move(state)` 与 UCI/UCCI 协议），实现**人机一步步对弈**与 **MoonBit vs Python 实时可视化步进观战**，同步展示评估条、PV 主变、Top-K 候选评分与每步真实脚本通信日志，页面下方附带残局实验室与自定义 FEN 加载。

---

## 目录结构

```text
moon-board-ai/
├── core/               # 通用博弈 Trait、紧凑 Action 与确定性 RNG
├── search/
│   ├── tt/             # Zobrist 哈希与置换表
│   ├── alphabeta/      # Negamax Alpha-Beta + ID + 静态搜索 + Multi-PV
│   ├── mcts/           # 确定性 UCT MCTS
│   └── baselines/      # Greedy / Random 与统一 EngineKind 调度
├── sdk/                # GameSession、4 档难度、Undo/Redo、Top-K Hint
├── arena/              # 多算法自动循环赛、换先统计、Elo 估算与 Markdown/JSON 报表
├── games/
│   ├── gomoku/         # 五子棋规则与四方向棋型评估 (纯自研)
│   ├── chess/          # 国际象棋适配、FIDE 和棋裁决、Tapered PST 与战术测试
│   └── xiangqi/        # 中国象棋适配、增量 Zobrist、长将判负、9×10 PST 与战术测试
├── protocol/
│   ├── uci/            # 国际象棋精简 UCI 协议处理器
│   └── ucci/           # 中国象棋精简 UCCI 协议处理器
├── bridge/web/         # MoonBit foreign_library JS/ESM 桥接层
├── bridge/stdio/       # MoonBit stdin/stdout 协议与外部裁判桥接层
├── bin/                # 实时 UCI/UCCI 启动脚本与规则裁判进程
├── tools/              # Python 可视化对弈服务 (web_studio.py)、CLI 裁判 (ai_duel.py) 与示例 Python Bot
├── web/                # 零构建浏览器三合一可视化对弈工坊（拖入 .py 脚本、实时步进与残局实验室）
├── cmd/cli/            # CLI 演示、FEN/XiangqiFEN 残局求解、UCI/UCCI 与 Arena 跑分
├── lib.mbt             # 顶层门面便捷 API
├── README.mbt.md       # 可执行文档测试 (moon test 自动验证)
└── .github/workflows/  # 全后端 CI (wasm-gc / wasm / js / web build / fmt / mbti)
```

---

## 实测 Arena 基准示例（`moon run cmd/cli -- arena`）

9×9 五子棋四引擎换先循环赛（每对 2 局，共 12 局）：

| Rank | Engine | Games | W | D | L | Score% | Avg Nodes/Move |
| :-: | :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| 1 | AlphaBeta-d2 | 6 | 6 | 0 | 0 | 100% | 173 |
| 2 | Greedy | 6 | 4 | 0 | 2 | 66% | 41 |
| 3 | MCTS-40 | 6 | 1 | 1 | 4 | 25% | 41 |
| 4 | Random | 6 | 0 | 1 | 5 | 8% | 1 |

---

## 快速开始

### 1. 全后端检查与测试

```bash
moon check --target all --deny-warn
moon fmt --check
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
moon test --target js --deny-warn
```

### 2. CLI 演示与残局测评

```bash
# 运行完整演示（国际象棋 + 中国象棋 + 五子棋 + 四算法 Arena）
moon run cmd/cli

# 单独运行各子模式
moon run cmd/cli -- chess
moon run cmd/cli -- xiangqi
moon run cmd/cli -- gomoku
moon run cmd/cli -- arena
moon run cmd/cli -- uci-demo
moon run cmd/cli -- ucci-demo

# 直接分析任意国际象棋 FEN / 中国象棋 XiangqiFEN 残局
moon run cmd/cli -- fen "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1" 4
moon run cmd/cli -- xfen "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1" 2
```

### 3. 启动真实 UCI / UCCI 标准输入输出引擎（可接入 CuteChess / 象棋巫师）

```powershell
# 编译 MoonBit 桥接模块（同时产出 web/engine.js 与 bridge/stdio）
.\web\build.ps1

# 直接运行实时 stdin/stdout 引擎（或将其路径配置到 CuteChess / Arena / 象棋巫师 / BHGUI）
.\bin\moon-uci.cmd     # 国际象棋 UCI 引擎（支持 wtime/btime/movetime/depth/stop）
.\bin\moon-ucci.cmd    # 中国象棋 UCCI 引擎（支持 time/increment/banmoves/depth/stop）
# Linux/macOS 可直接运行: node bin/moon-uci.mjs / node bin/moon-ucci.mjs
```

### 4. 让两个 Python AI 脚本互打评测（第三方裁判模式）

无需安装任何第三方 Python 包，直接用内置裁判让两个 Python 脚本（或 Python 脚本 vs MoonBit 引擎）互下多局并自动统计胜率与 Elo 差：

```powershell
# 1) Gemini 4 Neon 旗舰引擎脚本 vs 基础贪心示例脚本（国际象棋换先连打 4 局）
python tools/ai_duel.py --game chess --bot-a "python tools/bots/gemini_4_neon_bot.py" --name-a Gemini-4-Neon --bot-b "python tools/bots/py_greedy_bot.py" --name-b PyGreedy --games 4

# 2) 让 Gemini 4 Neon 旗舰脚本直接挑战 MoonBit Alpha-Beta 引擎
python tools/ai_duel.py --game chess --bot-a "node bin/moon-uci.mjs" --name-a MoonBit-AB --bot-b "python tools/bots/gemini_4_neon_bot.py" --name-b Gemini-4-Neon --games 2 --depth 3

# 3) 中国象棋外部 AI 对战评测
python tools/ai_duel.py --game xiangqi --bot-a "node bin/moon-ucci.mjs" --name-a MoonBit-UCCI --bot-b "python tools/bots/py_random_bot.py" --name-b PyRandom --games 2 --depth 2
```

### 5. 启动浏览器可视化 Python 对弈工坊（零前端构建 / 零第三方 Python 依赖）

```powershell
# 1. 编译 MoonBit JS 桥接模块到 web/engine.js
.\web\build.ps1
# (Linux/macOS: moon build bridge/web --target js --release && cp _build/js/release/build/bridge/web/web.js web/engine.js)

# 2. 启动可视化对弈工坊服务（支持拖入或一键导入 Python 脚本实时一步步对弈）
python tools/web_studio.py --port 8080
# 或在 Windows 直接运行: .\web\start-studio.ps1
# 浏览器打开 http://127.0.0.1:8080 即可拖入 .py 脚本、人机对弈或逐步观看 MoonBit vs Python 实战！
```

---

## 开源致谢与许可证

- 本项目全部自研源码与前端原创矢量图形（包括 [`web/pieces.js`](web/pieces.js) 中的 `64×64` 原创国际象棋/中国象棋/五子棋 SVG 棋子）均采用 **[MIT License](LICENSE)** 开源。
- 国际象棋底层位棋盘与走法生成规则复用 MoonBit 社区包 [`L76148/moonchess`](https://github.com/L76148/moonchess)（`Apache-2.0` License）。
- 中国象棋底层规则与中文记谱复用 MoonBit 社区包 [`wbgxiaosu/xiangqi`](https://github.com/wbgxiaosu/xiangqi)（`Apache-2.0` License）。
- 完整第三方依赖与资源来源说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
