# 架构范围与外部包依赖边界（Scope & Dependency Boundaries）

本文档明确 `dingyinpc/moon-board-ai` 的分层边界、原创代码与外部 `mooncakes.io` 包依赖的清晰界限，以及明确不做（Out-of-Scope）的范围。

## 1. 分层架构：核心层 vs 适配层 vs 应用交付层

| 层次 | 目录 | 归属 | 核心职责 |
| :--- | :--- | :---: | :--- |
| **零依赖抽象层** | `core/` | 原创（MIT） | `BoardGame` / `EvaluatableGame` Trait、紧凑整数 `Action`、`SearchResult`、跨后端确定性 `Rng` |
| **通用搜索层** | `search/tt/`、`search/alphabeta/`、`search/mcts/`、`search/baselines/` | 原创（MIT） | 游戏无关的 Zobrist/TT、PVS+Aspiration+LMR+History Alpha-Beta（含静态搜索、Multi-PV、根着过滤、协作中断）、UCT MCTS、Greedy/Random |
| **开发 SDK 与评测** | `sdk/`、`arena/`、`lib.mbt` | 原创（MIT） | `GameSession`（4 档难度、悔棋/重做、Top-K 提示）、自动换先循环赛、Elo 估算与 Markdown/JSON 报表 |
| **标准协议层** | `protocol/uci/`、`protocol/ucci/` | 原创（MIT） | 完整 UCI (April 2006) 与 UCCI (v3.0) 状态机与增量搜索接口 |
| **棋类适配层** | `games/gomoku/`（纯自研）<br>`games/chess/`、`games/xiangqi/`（原创适配器） | 原创（MIT） | 实现 `@core` Trait；其中 `gomoku` 规则与 VCF 求解器全自研，`chess` / `xiangqi` 通过 `moon.mod` 依赖社区规则包并补齐完整裁判、评估与开局库 |
| **桥接与交互交付** | `bridge/web/`、`bridge/stdio/`、`cmd/cli/`、`bin/`、`web/`、`start.cmd` | 原创（MIT） | JS/ESM 桥接、MoonBit 原生 SVG 棋子/棋盘（`bridge/web/assets.mbt`）、异步协议 Worker、一键零 Python 浏览器/终端对弈与可选 `.py` 拖入兼容 |

## 2. 原创模块 vs `mooncakes.io` 外部包依赖边界表

> **性质声明**：本项目为**原生架构 + 标准包依赖项目，非上游源码移植/搬运项目**。本仓库**未拷贝任何一行上游源码文件**，仅在 `moon.mod` 中规范声明以下两个 Apache-2.0 社区包作为底层走法与棋盘表示依赖。

| 外部包名 | 版本 | 许可证 | 上游仓库 | 导入使用的能力 | 本仓库使用文件 | 本仓库原创增量能力 |
| :--- | :---: | :---: | :--- | :--- | :--- | :--- |
| `L76148/moonchess` | `0.1.1` | `Apache-2.0` | https://github.com/L76148/moonchess | `Position`、位棋盘状态、合法走法生成、FEN 解析、Zobrist 哈希 | `games/chess/chess.mbt`、`games/chess/eval.mbt`、`bridge/web/bridge.mbt` | `@core` Trait 适配、FIDE 和棋裁决（逼和/50 步/三重复/子力不足）、零分配 `UInt64` 位棋盘结构评估、伪合法优先吃子静态走法生成、多分支开局库（`book.mbt`）、UCI 2006 全协议 |
| `wbgxiaosu/xiangqi` | `0.2.3` | `Apache-2.0` | https://github.com/wbgxiaosu/xiangqi | `Board`、`Piece`、走法合法性校验、中文/ICCS 记谱与 FEN 解析 | `games/xiangqi/xiangqi.mbt`、`games/xiangqi/eval.mbt`、`bridge/web/bridge.mbt` | `@core` Trait 适配、90×14 增量 Zobrist 哈希、困毙判负、60 回合自然限着、单方连续将杀**长将判负**、士象全/过河兵/中炮/肋道车战略评估、多分支开局库（`book.mbt`）、UCCI 3.0 全协议 |

完整依赖与媒体素材来源见 [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)。

## 3. 明确不在本版本范围内（Out-of-Scope）

为保持架构聚焦与长期可维护性，本版本（`v0.1.0`）明确不包含：

1. **神经网络 / NNUE 评估与外部权重文件**：搜索评估坚持纯算法与零外部二进制权重，确保跨 `wasm-gc / wasm / js` 轻量确定性运行；
2. **商业级绝对棋力对标（如 Stockfish / Pikafish）**：项目定位是通用博弈 AI 基础库、SDK 与标准协议参考实现，而非专用汇编/多线程顶级竞赛引擎；
3. **在线联机对战服务器 / 账号匹配系统**：浏览器对弈台定位为本地离线零依赖交互工作台；
4. **细分地区变体规则**：国际象棋不含 75 步/五次重复变体与复杂 help-mate 证明；中国象棋复杂亚规长捉/一将一捉按 UCCI 3.0 惯例交由外部裁判通过 `banmoves` 下发；五子棋明确为无禁手自由规则（Freestyle Gomoku，不实现连珠黑方三三/四四/长连禁手）。
