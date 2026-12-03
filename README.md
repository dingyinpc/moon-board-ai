# moon-board-ai

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**`dingyinpc/moon-board-ai`** 是一个用 **MoonBit** 编写的**游戏无关（Game-Agnostic）通用棋类博弈 AI 搜索引擎与游戏开发 SDK**。

核心搜索层与 SDK 层采用纯 MoonBit 零外部依赖设计，任意双人零和回合制棋类只需实现统一的 `@core.BoardGame` / `@core.EvaluatableGame` Trait，即可直接接入四大搜索算法、4 档难度预设、悔棋/重做、Top-K 可解释走法提示与标准对弈协议。

---

## 核心特性

### 1. 统一 Trait 抽象与四大搜索算法
- **`core/`**：定义 `BoardGame`、`EvaluatableGame`、紧凑整数 `Action`、`SearchResult / SearchStats / ScoredMove` 以及跨后端确定性 `Rng`（XorShift64*）。
- **`search/tt/`**：通用确定性 `ZobristTable` 与深度优先替换的固定容量置换表 `TranspositionTable`（含将杀分 ply 归一化）。
- **`search/alphabeta/`**：Negamax + Alpha-Beta 剪枝 + 迭代加深（Iterative Deepening）+ 静态搜索（Quiescence Search）+ 置换表 + MVV-LVA / Killer 走法排序 + **Multi-PV Top-K 精确评分与主变路径（PV）提取**。
- **`search/mcts/`**：确定性 UCT 蒙特卡洛树搜索，无需手写启发式评估也可搜索任意 `BoardGame`，输出根节点访问量分布与胜率估计。
- **`search/baselines/`**：1 层启发式 `Greedy`（支持可控噪声模拟新手失误）、确定性 `Random` 基准与统一 `EngineKind` 调度器。

### 2. 开箱即用的游戏开发 SDK（`sdk/`）
- **4 档难度预设**：`Beginner` / `Intermediate` / `Hard` / `Master`。
- **`GameSession[G]`**：统一管理合法走法校验、历史记录栈、单步 `undo` / `redo`、人机双步 `undo_turn`、重复局面计数、`hint(top_k)` 与 `ai_move`。

### 3. 内置棋类与协议支持
- **五子棋（`games/gomoku/`，纯自研）**：支持 `9×9 ~ 15×15` 可配置棋盘、增量 Zobrist 哈希、局部邻域候选剪枝、四方向棋型评估（连五/活四/冲四/活三/眠三/活二）与急所排序。
- **国际象棋（`games/chess/`）**：基于社区开源规则核心 [`L76148/moonchess`](https://github.com/L76148/moonchess)（Apache-2.0），补齐 FIDE 完整和棋裁决（逼和、50 步、三次重复、子力不足）、中残局平滑插值子力位置表（Tapered PST）、双象加分、MVV-LVA 与静态搜索吃子生成，支持标准 **FEN** 导入导出与经典杀棋/防送后战术验证。
- **精简 UCI 协议（`protocol/uci/`）**：纯字符串行进/行出状态机，支持 `uci`、`isready`、`ucinewgame`、`setoption`（切换深度与四大算法）、`position startpos/fen moves ...`、`go depth/nodes` 与 `d` 棋盘调试输出。

---

## 目录结构

```text
moon-board-ai/
├── core/               # 通用博弈 Trait、类型与确定性 RNG
├── search/
│   ├── tt/             # Zobrist 哈希与置换表
│   ├── alphabeta/      # Negamax Alpha-Beta + 迭代加深 + 静态搜索 + Multi-PV
│   ├── mcts/           # 确定性 UCT MCTS
│   └── baselines/      # Greedy / Random 与统一 EngineKind 调度
├── sdk/                # GameSession、4 档难度、Undo/Redo、Top-K Hint
├── games/
│   ├── gomoku/         # 五子棋规则与四方向棋型评估
│   └── chess/          # 国际象棋适配、FIDE 和棋裁决、Tapered PST 与战术测试
├── protocol/
│   └── uci/            # 国际象棋精简 UCI 协议处理器
├── cmd/cli/            # 可复现 CLI 演示与 FEN 残局分析工具
├── lib.mbt             # 顶层门面便捷入口
├── README.mbt.md       # 可执行文档测试 (moon test 自动验证)
└── .github/workflows/  # 多后端 CI (wasm-gc / wasm / js / fmt / mbti)
```

---

## 快速运行与验证

```bash
# 1. 全后端静态检查（警告即错误）
moon check --target all --deny-warn

# 2. 运行全部单元测试（含 README.mbt.md 可执行文档测试）
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
moon test --target js --deny-warn

# 3. 一键运行全部 CLI 演示（国际象棋残局 + 五子棋 + UCI 协议）
moon run cmd/cli

# 4. 直接分析任意国际象棋 FEN 局面（指定搜索深度）
moon run cmd/cli -- fen "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1" 4
moon run cmd/cli -- gomoku
moon run cmd/cli -- uci-demo
```

---

## 路线图（Phase 2 计划）

- [ ] **中国象棋（`games/xiangqi/`）与 UCCI 协议（`protocol/ucci/`）**：完整支持 XiangqiFEN、中文纵线记谱、飞将/蹩马腿/塞象眼/长将判负与象棋子力位置表评估。
- [ ] **多算法自动竞技场（`arena/`）**：支持换先公平对战、胜平负统计、先手胜率、平均节点数与 Elo 差估算报表导出。
- [ ] **浏览器零构建可视化对战页（`bridge/web/` + `web/`）**：MoonBit 编译至 JS/Wasm，在浏览器内畅玩三款棋、切换四大算法与难度、可视化 Top-K 提示与 PV 主变路径。

---

## 开源致谢与许可证

- 本项目采用 **[MIT License](LICENSE)** 开源。
- 国际象棋底层位棋盘与走法生成规则复用了 MoonBit 社区开源包 [`L76148/moonchess`](https://github.com/L76148/moonchess)（`Apache-2.0` License）。
