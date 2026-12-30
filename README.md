# moon-board-ai

[![CI](https://github.com/dingyinpc/moon-board-ai/actions/workflows/ci.yml/badge.svg)](https://github.com/dingyinpc/moon-board-ai/actions/workflows/ci.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-v0.1.1-f59e0b.svg)](https://mooncakes.io/docs/dingyinpc/moon-board-ai)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Targets](https://img.shields.io/badge/MoonBit-wasm--gc%20%7C%20wasm%20%7C%20js-7c3aed.svg)](.github/workflows/ci.yml)

**`dingyinpc/moon-board-ai`** 是一个用 **MoonBit** 编写的**游戏无关（Game-Agnostic）通用棋类博弈 AI 搜索引擎、游戏开发 SDK 与多算法自动评测竞技场**。

> **作为 MoonBit 依赖安装（补丁版 `v0.1.1`）**：`moon add dingyinpc/moon-board-ai@0.1.1` · 包文档：[mooncakes.io/docs/dingyinpc/moon-board-ai](https://mooncakes.io/docs/dingyinpc/moon-board-ai)
> **专题文档**：[架构范围与外部包依赖边界 (`docs/SCOPE.md`)](docs/SCOPE.md) · [UCI / UCCI 协议符合性对照 (`docs/PROTOCOLS.md`)](docs/PROTOCOLS.md) · [AI 辅助开发与可解释性说明 (`docs/AI_USAGE.md`)](docs/AI_USAGE.md) · [验收核对说明 (`docs/ACCEPTANCE_NOTES.md`)](docs/ACCEPTANCE_NOTES.md)

核心搜索层、SDK 与 Arena 层采用纯 MoonBit 零外部依赖设计。任意双人零和回合制棋类只需实现统一的 `@core.BoardGame` / `@core.EvaluatableGame` Trait，即可直接解锁四大搜索算法、4 档难度预设、悔棋/重做、Top-K 可解释走法提示、多算法自动竞技场、UCI/UCCI 协议以及浏览器零构建可视化对弈。

---

## 分层解耦架构

```mermaid
flowchart TB
  subgraph Games["棋类适配层（实现统一 Trait 即可零改动接入全部引擎）"]
    G1["games/chess/<br/>国际象棋 + FIDE 和棋裁决 + 参数化几何评估"]
    G2["games/xiangqi/<br/>中国象棋 + 增量 Zobrist + 长将判负 + 中英文记谱"]
    G3["games/gomoku/<br/>五子棋（纯自研）+ 四方向棋型评估"]
  end
  Core["core/ 零外部依赖核心抽象<br/>BoardGame · EvaluatableGame · Action · Rng"]
  subgraph Search["通用博弈搜索层（完全游戏无关）"]
    S1["search/alphabeta/<br/>ID + 静态搜索 + TT + Multi-PV + 根着过滤 + 协作中断"]
    S2["search/mcts/<br/>确定性 UCT 蒙特卡洛树搜索"]
    S3["search/baselines/<br/>Greedy / Random + 统一 EngineKind 调度"]
  end
  subgraph Apps["应用交付与协议生态"]
    A1["sdk/ + arena/<br/>GameSession · 4 档难度 · 自动循环赛 Elo"]
    A2["protocol/uci & ucci + bin/<br/>完整 UCI 2006 / UCCI 3.0（Worker + SharedArrayBuffer）"]
    A3["bridge/web + web/ + bin/<br/>零 Python 纯 MoonBit 浏览器与终端人机 · 可选外部脚本评测"]
  end
  Games --> Core --> Search --> Apps
```

---

## 核心特性一览

### 1. 统一 Trait 抽象与四大搜索算法
- **`core/`**：定义 `BoardGame`、`EvaluatableGame`、紧凑整数 `Action`、`SearchResult / SearchStats / ScoredMove` 以及跨后端确定性 `Rng`（XorShift64*）。
- **`search/tt/`**：通用确定性 `ZobristTable` 与深度优先替换固定容量置换表 `TranspositionTable`（含将杀分 ply 归一化）。
- **`search/alphabeta/`**：**PVS（主变搜索）+ Aspiration Windows（非对称期望窗口）+ LMR（晚着缩减）+ History 历史启发** + 迭代加深 + 静态搜索 + 置换表 + MVV-LVA / Killer 走法排序 + **Multi-PV Top-K 精确评分与主变路径（PV）提取** + 根节点 `root_moves_filter` 与协作中断。
- **`search/mcts/`**：确定性 UCT 蒙特卡洛树搜索，无需手写启发式评估也可搜索任意 `BoardGame`，输出根节点访问量分布与胜率估计。
- **`search/baselines/`**：1 层启发式 `Greedy`（支持可控噪声模拟新手失误）、确定性 `Random` 基准与统一 `EngineKind` 四引擎调度器。

### 2. 游戏开发 SDK 与自动竞技场
- **`sdk/`**：内置 4 档难度预设（`Beginner / Intermediate / Hard / Master`）与 `GameSession[G]`（合法走法校验、单步 `undo`/`redo`、人机双步 `undo_turn`、重复局面统计与 Top-K `hint`）。
- **`arena/`**：多算法自动互打竞技场，支持自动交换先后手、全循环赛（Round-Robin）、先手胜率统计、平均每步节点数、Elo 差估算以及 Markdown / JSON 报表一键导出。

### 3. 三大棋类 + UCI / UCCI 协议 + 浏览器可视化对战台
- **国际象棋（`games/chess/` + `protocol/uci/`）**：复用社区位棋盘核心 [`L76148/moonchess`](https://github.com/L76148/moonchess)（Apache-2.0），支持常见和棋裁决（逼和、50 步、三次重复、子力不足）、**零堆分配 `UInt64` 位棋盘结构评估**（中残局平滑插值、双象、叠兵/孤兵/通路兵、开放线车、王翼兵盾）、纯 MoonBit 经典开局库（`book.mbt`）、伪合法优先吃子静态搜索，支持标准 **FEN** 导入导出与 **完整 UCI（April 2006）必需交互协议**（含 `searchmoves` 根着限制、`MultiPV`、`Ponder`/`ponderhit`、`mate`、`debug`/`register` 与异步 `go infinite` / `stop`）。
- **中国象棋（`games/xiangqi/` + `protocol/ucci/`）**：复用社区象棋规则库 [`wbgxiaosu/xiangqi`](https://github.com/wbgxiaosu/xiangqi)（Apache-2.0），提供 90×14 增量 Zobrist 哈希、**长将判负（`长将`）、困毙判负与 FEN 60 回合自然限着**裁决、中英文纵线记谱双向解析（如 `"炮二平五"` / `"h2e2"`）、几何与战略评估（**士象全防线、双过河兵联动、中炮牵制、肋道车**）、纯 MoonBit 象棋开局库（`book.mbt`）与 **完整 UCCI（v3.0）必需交互协议**（含根着 `banmoves` / `searchmoves`、`probe`→`pophash`、`go draw`、`ponder`/`ponderhit`、`usemillisec`、`go depth infinite` 与异步 `stop`）。
- **五子棋（`games/gomoku/`，纯自研）**：支持 `5×5 ~ 15×15` 可配置棋盘、增量 Zobrist 哈希、局部邻域候选剪枝、四方向棋型评估与 **纯 MoonBit 瞬时杀招及 VCF（连续冲四绝杀）求解器（`vcf.mbt`）**。
- **零 Python 纯 MoonBit 浏览器与终端人机对弈 + 拖入 `.py` 零接触兼容（`bridge/web/` + `web/` + `bin/moon-studio.mjs` + `bin/moon-play.mjs`）**：利用 MoonBit `foreign_library` 将 8 个原生引擎、棋盘/棋子 SVG 矢量渲染（`bridge/web/assets.mbt`）与残局库全部编译为单文件 `web/engine.js`。统一入口 `bin/moon-studio.mjs` 在**无 Python 环境**下直接畅玩全套纯 MoonBit 人机与双 AI 观战；当本机装有 Python 时，拖入可信的 `.py` 脚本（自动识别 `def choose_move(state)` 与 UCI/UCCI）即可**零接触自动配对 MoonBit Neon 并立即开打**。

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
│   ├── chess/          # 国际象棋适配、FIDE 和棋裁决、参数化几何评估与战术测试
│   └── xiangqi/        # 中国象棋适配、增量 Zobrist、长将判负、几何评估与战术测试
├── protocol/
│   ├── uci/            # 国际象棋完整 UCI (April 2006) 协议（含 searchmoves/MultiPV/Ponder/mate/stop）
│   └── ucci/           # 中国象棋完整 UCCI (v3.0) 协议（含 banmoves/searchmoves/probe/draw/ponder/stop）
├── bridge/web/         # MoonBit foreign_library JS/ESM 桥接层
├── bridge/stdio/       # MoonBit stdin/stdout 协议与外部裁判桥接层
├── bin/                # 统一入口 (moon-studio 零 Python+拖入 .py 零接触 / moon-play / moon-duel / UCI / UCCI)
├── tools/              # MoonBit vs 纯 Python 速度对比基准 (bench_moonbit_vs_python.py) 与对照示例脚本
├── web/                # 零前端构建浏览器三合一纯 MoonBit 人机与双 AI 对弈平台（SVG 棋子/棋盘均由 MoonBit 导出）
├── cmd/cli/            # CLI 演示、FEN/XiangqiFEN 残局求解、UCI/UCCI 与 Arena 跑分
├── lib.mbt             # 顶层门面便捷 API
├── README.mbt.md       # 可执行文档测试 (moon test 自动验证)
└── .github/workflows/  # 全后端 CI (wasm-gc / wasm / js / web build / fmt / mbti)
```

---

## 实测基准：PVS+LMR 剪枝效率 & MoonBit vs 纯 Python 性能/棋力对比

### 1. MoonBit 内部搜索剪枝实测（`moon run cmd/cli -- bench`）

对比普通 Negamax Alpha-Beta 与升级后的 **PVS + 非对称 Aspiration Windows + LMR + History 启发**（同深度 `d=4`、同零分配位棋盘评估）：

| 测试局面 | Plain AB 节点数 | PVS+LMR+History 节点数 | 节点削减 | 最佳着法 |
| :--- | ---: | ---: | ---: | :---: |
| 西西里开放局（`d=4`） | 6,872 | **3,971** | **-42%** | `f1c4` |
| 后翼弃兵中局（`d=4`） | 13,896 | **7,192** | **-48%** | `e1g1` |
| 强制两步杀残局（`d=4`） | 962 | **937** | **-2%** | `e2e8` |

### 2. 编译态 MoonBit vs 纯 Python Alpha-Beta 实测（`python tools/bench_moonbit_vs_python.py`）

将原本 3,700+ 行纯 Python 引擎核心全部用纯 MoonBit 原生重写后，与同深度纯 Python Alpha-Beta 基线（`tools/bots/py_ab_baseline.py`，甚至未开静态搜索）在相同局面上直测：

| 测试局面 | MoonBit 耗时（含静态搜索+位棋盘评估） | 纯 Python 基线耗时 | 加速比 |
| :--- | ---: | ---: | ---: |
| 西西里防御（`d=3`） | **106.3 ms**（1,808 nodes） | 199.7 ms（1,422 nodes） | **1.9×** |
| 后翼弃兵中局（`d=3`） | **125.9 ms**（2,988 nodes） | 321.2 ms（1,678 nodes） | **2.5×** |
| 战术两步杀（`d=4`） | **23.6 ms**（937 nodes） | 587.9 ms（4,053 nodes） | **24.9×** |
| **总耗时对比** | **255.9 ms** | **1,108.8 ms** | **4.3× 更快** |

**同深度实战对弈（`node bin/moon-duel.mjs --game chess --bot-a "python tools/bots/gemini_4_neon_bot.py" --name-a MoonBit-Neon --bot-b "python tools/bots/py_ab_baseline.py" --name-b PyAlphaBeta --games 2 --depth 3`）：**
- **比分**：`MoonBit-Neon` **2 - 0 - 0** 完胜 `PyAlphaBeta`（白方 57 步将杀、黑方 46 步将杀，预估 **Elo +400**，零弃权）。
- **每步平均耗时**：`MoonBit-Neon` **67.3 ms/步** vs `PyAlphaBeta` **144.3 ms/步**（速度超 **2.1×** 且棋力大幅领先）。

### 3. Arena 四算法自动循环赛基准（`moon run cmd/cli -- arena`）

9×9 五子棋四引擎换先循环赛（每对 2 局，共 12 局）：

| Rank | Engine | Games | W | D | L | Score% | Avg Nodes/Move |
| :-: | :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| 1 | AlphaBeta-d2 | 6 | 6 | 0 | 0 | 100% | 175 |
| 2 | Greedy | 6 | 4 | 0 | 2 | 66% | 41 |
| 3 | MCTS-40 | 6 | 1 | 1 | 4 | 25% | 41 |
| 4 | Random | 6 | 0 | 1 | 5 | 8% | 1 |

---

## 快速开始

安装 [MoonBit 工具链](https://www.moonbitlang.com/download/)（`moonc ≥ 1.0.0-rc3`）。JS 测试、网页对弈和协议入口还需 Node.js，本文使用 Node.js 24。外部 Python 脚本和对照基准另需 Python 3。

```bash
git clone https://github.com/dingyinpc/moon-board-ai.git
cd moon-board-ai
moon update
moon run cmd/cli -- chess
```

国际象棋示例的首个残局应给出 `e2e8`。JS 后端也可以直接运行 `moon run cmd/cli --target js -- arena`。

### 1. 全后端检查与测试

> **本地实测验证工具链**：`moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9`（满足验收要求 `moonc ≥ 1.0.0-rc3`；GitHub Actions CI 每次运行均通过 `moon version --all` 记录实时工具链版本并全量通过三端检查）。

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
moon run cmd/cli -- bench
moon run cmd/cli -- uci-demo
moon run cmd/cli -- ucci-demo

# 一键复现编译态 MoonBit vs 纯 Python 速度对比基准
python tools/bench_moonbit_vs_python.py

# 直接分析任意国际象棋 FEN / 中国象棋 XiangqiFEN 残局
moon run cmd/cli -- fen "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1" 4
moon run cmd/cli -- xfen "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1" 2
```

### 3. 启动真实 UCI / UCCI 标准输入输出引擎（可接入 CuteChess / 象棋巫师）

```powershell
# 编译 MoonBit 桥接模块（同时产出 web/engine.js 与 bridge/stdio）
.\web\build.ps1

# 直接运行实时 stdin/stdout 引擎（基于 Worker + SharedArrayBuffer，支持标准 GUI 接入、searchmoves 与中途 stop）
.\bin\moon-uci.cmd     # 国际象棋 UCI (April 2006) 引擎（含 searchmoves/ponder/ponderhit/mate/MultiPV/stop）
.\bin\moon-ucci.cmd    # 中国象棋 UCCI (v3.0) 引擎（含 banmoves/searchmoves/probe/draw/ponder/stop）
# Linux/macOS 可直接运行: node bin/moon-uci.mjs / node bin/moon-ucci.mjs
```

---

## UCI / UCCI 完整协议兼容目标、边界与实测交互案例

为确保外部专业对弈 GUI（CuteChess、Arena、En Croissant、象棋巫师 / 兵河界面等）的完整分析与对弈流程，项目将 **UCI（April 2006）** 与 **UCCI（v3.0）** 的全部必需交互行为均纳入交付并已通过三端单测与真实子进程验证：

| 协议 | 最终目标标准 | 已完整实现并验证的必需协议行为 | 非必需外部资源说明 |
| :--- | :--- | :--- | :--- |
| **UCI** | **Universal Chess Interface（April 2006 规范）完整必需行为** | **GUI→引擎**：`uci`、`debug [on\|off]`、`isready`（搜索期实时返回 `readyok`）、`setoption name Hash\|Clear Hash\|MultiPV\|Ponder\|Depth\|Engine\|Simulations ...`、`register`（`later` / `name ... code ...`）、`ucinewgame`、`position [startpos\|fen] [moves ...]`、`go` 全参数（**`searchmoves <m1>...`** 严格限定根节点候选着法且不污染置换表、无合法候选返回 `bestmove 0000`；`ponder`、`wtime`/`btime`/`winc`/`binc`/`movestogo`、`depth`、`nodes`、`mate <x>`、`movetime`、`infinite` 保持至收到 `stop` 才输出 `bestmove`）、**`stop`**（Worker + `SharedArrayBuffer` 毫秒级中断）、**`ponderhit`**（从后台思考无缝切入正式计时搜索）、`quit`、`d`<br>**引擎→GUI**：`id`、`option`、`uciok`、`readyok`、`registration checking\|ok`、`info depth ... [multipv k] score [cp\|mate] nodes ... pv ...`、`info string ...`、`bestmove <move> [ponder <mv>]`（终局或限定空集返回 `bestmove 0000`） | 本项目以 MIT 开源，不引入商业防盗版 `copyprotection` 校验，也不随仓库内置第三方商业开局库文件 |
| **UCCI** | **Universal Chinese Chess Interface（UCCI v3.0 规范）完整必需行为** | **界面→引擎**：`ucci`、`debug [on\|off]`、`isready`（搜索期实时返回 `readyok`）、`setoption`（`depth`/`engine`/`hashsize`/`clearhash`/`usemillisec`/`ponder`/`newgame`）、`uccinewgame`、`position [startpos\|fen] [moves ...]`（同时兼容红方 `w`/`r` FEN 标记）、**`banmoves <m1>...`**（真实根着排除，全禁返回 `nobestmove`）、`go` 全参数（**`searchmoves <m1>...`**、`draw`、`ponder`、`depth`、`nodes`、`movetime`、`time`/`opptime`/`increment`/`oppincrement`/`movestogo`、`infinite`）、**`ponderhit [draw]`**、**`stop`**、**`probe [startpos\|fen] [moves ...]`**（查询置换表返回 `pophash`）、`quit`<br>**引擎→界面**：`id`、`option`、`ucciok`、`readyok`、`info depth ...`、`pophash [bestmove <mv>] [exact\|lowerbound\|upperbound <score> depth <d>]`、`bestmove <move> [ponder <mv>] [draw]` / `nobestmove`、`bye` | 仓库不打包第三方 `.obk`/`.bin` 开局库文件（`usebook`/`bookfiles` 选项可安全接收且默认关闭） |

### 三大棋类规则裁决边界说明

| 棋类 | 已完整实现的规则与裁决 | 明确界定的范围说明 |
| :--- | :--- | :--- |
| **国际象棋（`games/chess/`）** | 完整走法生成（含王车易位、吃过路兵、升变）、将杀、逼和、50 步自然限着（`halfmove_clock >= 100`）、三次重复和棋、基础子力不足和棋（`K vs K`、`K+N/B vs K`、同色格 `K+B vs K+B`）、终局走法拦截 | 不另行区分 75 步 / 五次重复强制和棋变体，也不包含超出上述标准子力组合的复杂死局（help-mate 不可达）静态证明 |
| **中国象棋（`games/xiangqi/`）** | 完整走法生成、将帅照面、将杀与困毙判负、60 回合（120 半回合）无吃子自然限着和棋、三次重复和棋、单方连续将杀的**长将判负**、中英文记谱双向解析、终局走法拦截 | 复杂亚规长捉 / 一将一捉（perpetual chase）不在引擎内部规则层裁决，遵循 UCCI 3.0 惯例交由外部裁判 / GUI 通过 `banmoves` 下发禁着处理 |
| **五子棋（`games/gomoku/`）** | `5×5 ~ 15×15` 可配置棋盘（常用 `9×9` / `15×15`）、增量 Zobrist 哈希、**无禁手自由五子棋（Freestyle Gomoku，五连及以上判胜）**、满盘和棋 | 明确不实现连珠（Renju）黑棋三三/四四/长连禁手规则 |

### 限定候选着法（`searchmoves`）与搜索中途 `stop` / `ponderhit` 实测交互案例

`bin/moon-uci.mjs` 与 `bin/moon-ucci.mjs` 采用 **Node `worker_threads` + `SharedArrayBuffer` 原子停止标志位**，配合 MoonBit 搜索器内层每 256 节点一次的 `stop_probe` 协作检测、根节点 `root_moves_filter` 精确过滤（受限搜索不写入根置换表，防止污染后续全着法搜索）与逐层 `info_sink` 实时输出：

**1. 国际象棋 `node bin/moon-uci.mjs` — `searchmoves` 限定根着 + 全着法恢复 + `go infinite` 保持至 `stop` + `go ponder`/`ponderhit` 实测日志：**

> 测试局面 `6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1` 存在一步底线杀棋 `d1d8`；当 GUI 通过 `searchmoves d1d7 g1f1` 限定候选着法时，引擎严格只搜索并评估 `{d1d7, g1f1}` 而返回 `bestmove d1d7`，且随后不带限制的 `go depth 2` 立即找回杀棋 `bestmove d1d8`（证明无置换表污染）。

```text
> uci
id name moon-board-ai 0.1.1
id author dingyinpc
option name Depth type spin default 3 min 1 max 12
option name Engine type combo default alphabeta var alphabeta var mcts var greedy var random
option name Simulations type spin default 300 min 10 max 20000
option name Hash type spin default 2 min 1 max 64
option name Clear Hash type button
option name MultiPV type spin default 1 min 1 max 10
option name Ponder type check default false
uciok
> isready
readyok
> position fen 6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1
> go depth 3 searchmoves d1d7 g1f1
info depth 1 score cp 537 nodes 2 pv d1d7
info depth 2 score cp 528 nodes 15 pv d1d7 f7f5
info depth 3 score cp 537 nodes 87 pv d1d7 f7f5 f2f4
bestmove d1d7
> go depth 2
info depth 1 score mate 1 nodes 22 pv d1d8
bestmove d1d8
> go infinite
info depth 1 score mate 1 nodes 22 pv d1d8
> isready
readyok
> stop
bestmove d1d8
> position startpos moves e2e4 c7c5
> go ponder wtime 30000 btime 30000
> ponderhit
info depth 1 score cp 68 nodes 32 pv d2d4
info depth 2 score cp 38 nodes 226 pv d2d4 d7d5
info depth 3 score cp 42 nodes 1469 pv d2d4 d7d5 f1b5
info depth 4 score cp 37 nodes 3292 pv d2d4 d7d5 f1b5 b8c6
bestmove d2d4
> quit
```

**2. 中国象棋 `node bin/moon-ucci.mjs` — `searchmoves` 限定根着 + `probe`/`pophash` + `go infinite`/`stop` 实测日志：**

```text
> ucci
id name moon-board-ai-xiangqi 0.1.1
id copyright MIT License (c) 2026 dingyinpc
id author dingyinpc
option depth type spin min 1 max 10 default 3
option engine type combo var alphabeta var mcts var greedy var random default alphabeta
option hashsize type spin min 1 max 64 default 2
option clearhash type button
option usemillisec type check default true
option ponder type check default false
option newgame type button
ucciok
> isready
readyok
> position startpos
> go depth 2 searchmoves b2e2 c3c4
info depth 1 score 29 nodes 4 pv b2e2
info depth 2 score 10 nodes 112 pv b2e2 b7e7
bestmove b2e2
> go depth 2
info depth 1 score 29 nodes 61 pv b2e2 b7e7
info depth 2 score 10 nodes 625 pv b2e2 b7e7
bestmove b2e2
> probe startpos
pophash bestmove b2e2 exact 10 depth 2
> position startpos moves h2e2 h9g7
> go infinite
info depth 1 score 29 nodes 42 pv b0c2
info depth 2 score 10 nodes 400 pv b0c2 b7e7
info depth 3 score 12 nodes 1958 pv b0c2 b7e7 h0g2
info depth 4 score 13 nodes 4619 pv b2c2 b7e7 h0g2 b9a7
> isready
readyok
> stop
info depth 4 score 13 nodes 6856 pv b2c2 b7e7 h0g2 b9a7 a0a2
bestmove b2c2
> quit
bye
```

### 4. 纯 MoonBit 零 Python 人机对弈（浏览器可视化 & 终端直玩）

**完全无需安装 Python**，直接运行编译后的 MoonBit 原生引擎（内置 `Neon` / `Hydrogen` 旗舰 PVS+LMR+开局库+VCF、`Alpha-Beta`、`MCTS` 与 SDK 4 档难度）：

```powershell
# 1. 编译 MoonBit JS 桥接模块到 web/engine.js（同时构建 bridge/stdio）
.\web\build.ps1
# (Linux/macOS: moon build bridge/web --target js --release && cp _build/js/release/build/bridge/web/web.js web/engine.js)

# 2A. 一键启动浏览器可视化人机对弈（自动开浏览器，关闭页面或窗口自动回收全部后台进程！）
.\start.cmd
# 或 PowerShell / 跨平台命令: .\web\start-studio.ps1  |  node bin/moon-studio.mjs --open --auto-exit
# 打开浏览器即可直接执子对抗 MoonBit Neon / Hydrogen / MCTS，拖入 .py 还可零接触自动开打！

# 2B. 终端交互式人机对弈（纯 Node 零 Python！支持国象 e2e4 / 象棋 炮二平五 / 五子棋 h8 / hint / undo）
.\bin\moon-play.cmd                              # 默认国际象棋 vs MoonBit Neon
node bin/moon-play.mjs --game xiangqi --engine neon   # 中国象棋中文/ICCS 记谱人机对弈
node bin/moon-play.mjs --game gomoku --engine hydrogen # 五子棋（含瞬时 VCF 求解器）人机对弈
```

### 5. 兼容外部 Python 脚本：拖入零接触对弈与 MoonBit 裁判 Elo 评测

> **只导入可信脚本。** 外部 Python 脚本以当前用户权限在本机运行，默认拖入后会自动开始对弈。服务没有提供安全沙盒。

`bin/moon-studio.mjs` 检测到 Python 3 后可导入脚本。命令行对战可使用 `bin/moon-duel.mjs` 进行 MoonBit 裁决与 Elo 统计。

```powershell
# 1) 浏览器拖入可信的 .py 脚本即可零接触自动开打（与纯 MoonBit 人机共用唯一入口！）
node bin/moon-studio.mjs --port 8080

# 2) 一键复现编译态 MoonBit vs 纯 Python Alpha-Beta 速度对比（4.3x 加速，两步杀 24.9x）
python tools/bench_moonbit_vs_python.py

# 3) MoonBit 裁判换先互打测 Elo（MoonBit 原生 Neon vs 纯 Python Alpha-Beta 基线）
node bin/moon-duel.mjs --game chess --bot-a "python tools/bots/gemini_4_neon_bot.py" --name-a MoonBit-Neon --bot-b "python tools/bots/py_ab_baseline.py" --name-b PyAlphaBeta --games 2 --depth 3

# 4) 中国象棋外部 AI 对战评测（MoonBit UCCI vs Python 脚本）
node bin/moon-duel.mjs --game xiangqi --bot-a "node bin/moon-ucci.mjs" --name-a MoonBit-UCCI --bot-b "python tools/bots/py_random_bot.py" --name-b PyRandom --games 2 --depth 2
```

---

## 开源致谢与许可证

- 本项目全部自研源码与原创矢量图形（包括 [`bridge/web/assets.mbt`](bridge/web/assets.mbt) 中由 MoonBit 原生生成的 `64×64` 国际象棋/中国象棋/五子棋 SVG 棋子与棋盘）均采用 **[MIT License](LICENSE)** 开源。
- 国际象棋底层位棋盘与走法生成规则复用 MoonBit 社区包 [`L76148/moonchess`](https://github.com/L76148/moonchess)（`Apache-2.0` License）。
- 中国象棋底层规则与中文记谱复用 MoonBit 社区包 [`wbgxiaosu/xiangqi`](https://github.com/wbgxiaosu/xiangqi)（`Apache-2.0` License）。
- 完整第三方依赖与资源来源说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
