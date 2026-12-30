# AI 辅助开发与成果可解释性说明（AI Usage & Explainability）

本项目在开发过程中使用了 AI 编程与多模态辅助工具提效，同时由项目维护者（`dingyinpc`）主导全部架构决策、协议边界界定、测试验收与开源合规审查。以下透明披露协作分工与质量把关机制。

## 1. 使用的工具

- **AI 编程协作工具**：Google Antigravity（代码起草、单测补充、跨后端重构、文档校对与回归验证）及 OpenSeek 审查助手（阶段二验收清单核对）及 Codex（0.1.1 和 0.1.2 缺陷修复、回归测试与发布验证）。
- **多模态素材生成工具**（详见 [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)）：
  - `web/assets/bg-salon.jpg`、`web/assets/wood-kaya.jpg`：内置 `image-generator` 生成；
  - `web/assets/bgm.m4a`：Google Flow Music（Lyria 模型）生成。

## 2. 维护者主导的关键技术决策

以下所有核心设计、取舍与边界均由维护者把控并可逐项解释：

1. **游戏无关 Trait 分层（`core/`）**：确定用零依赖 `@core.BoardGame` / `@core.EvaluatableGame` 将搜索器与棋规彻底解耦，确保同一套搜索/SDK/Arena 无需改动即可驱动任意双人零和棋类。
2. **外部包依赖而非源码拷贝（`moon.mod`）**：明确通过 `mooncakes.io` 引入 `L76148/moonchess@0.1.1` 与 `wbgxiaosu/xiangqi@0.2.3`（均为 Apache-2.0），不复制上游源码，在原创适配层补齐 FIDE 和棋、象棋长将/60 回合与增量 Zobrist。
3. **搜索与评估演进路径**：自主决定将原 Python 旗舰脚本核心迁移回纯 MoonBit，在 `search/alphabeta/` 落地 PVS + 非对称 Aspiration Windows + LMR + History 启发 + 根着过滤 + 协作中断，在 `games/chess/eval.mbt` 采用零堆分配 `UInt64` 位棋盘结构评估，在 `games/gomoku/vcf.mbt` 实现连续冲四 VCF 求解器。
4. **UCI (April 2006) / UCCI (v3.0) 协议交付**：自主确定将 `searchmoves`（防 TT 污染）、`banmoves`、`MultiPV`、`probe→pophash`、`go infinite` 与 `go ponder / ponderhit / stop` 全部纳入交付，并采用 `worker_threads` + `SharedArrayBuffer` 实现搜索中途响应 `isready` 与毫秒级中断。
5. **纯 MoonBit 一键人机与外部 `.py` 兼容**：决定将棋子/棋盘 SVG 生成下沉至 `bridge/web/assets.mbt`，用统一入口 `start.cmd` + `bin/moon-studio.mjs` 实现无 Python 畅玩、拖入 `.py` 零接触对弈与 SSE 关页全进程树回收。

## 3. AI 辅助范围

- 协助编写与重构部分 MoonBit 模块实现、单元测试、端到端验证脚本、前端交互胶水与技术文档；
- 协助定位性能瓶颈（如 `eval.mbt` 堆分配与 `negamax` 重复走法生成）、修复 Windows `cmd.exe` 的 CRLF 换行问题、补充协议边界测试。

## 4. 验证与质量把关

所有代码与文档变更均经过可复现的自动化门禁，而非盲目信任生成结果：

- **三端静态检查与零警告门禁**：`moon check --target all --deny-warn`、`moon fmt --check`、`moon info` 接口无漂移；
- **三端全量测试**：`moon test --deny-warn` 在 `wasm-gc`、`wasm`、`js` 全部通过（含 `README.mbt.md` 文档测试，共 68 项测试）；
- **真实子进程与交互冒烟验证**：CI 自动验证 `bin/moon-play.mjs`、`bin/moon-uci.mjs`、`bin/moon-ucci.mjs`（含异步 `go infinite`/`ponder`/`stop`）、`bin/moon-duel.mjs`、9 项 `cmd/cli` 演示及 `tools/bench_moonbit_vs_python.py`；
- **人工实机试玩验收**：维护者在本地通过 `start.cmd` 亲自测试棋感、开局多样性、界面名称及关页进程回收并提出修改要求，由维护者决定发布范围。
