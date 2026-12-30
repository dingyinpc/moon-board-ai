# 阶段二验收核对说明（Acceptance Notes）

> 说明：已通过初审的申报书 `PROPOSAL.md` 按官方“初审后不作大改”原则保持原样冻结；本文件作为阶段二验收的独立增量核对索引。

## 1. 验收版本与链接

- **验收版本**：`v0.1.2`（`moon.mod` = `mooncakes.io` = `git tag v0.1.2` 三处一致）
- **GitHub 仓库**：https://github.com/dingyinpc/moon-board-ai
- **mooncakes.io 包页**：https://mooncakes.io/docs/dingyinpc/moon-board-ai
- **安装验证命令**：`moon add dingyinpc/moon-board-ai@0.1.2`
- **本地验证工具链**：`moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9`（满足验收要求：`moonc ≥ 1.0.0-rc3`）
- **补丁范围**：在 `v0.1.0` 的基础上修复协议指令排队与退出、国际象棋将杀优先级、象棋 FEN 计数和 Node 命令行参数。公开 API 与依赖不变。

## 2. 验收证据索引

| # | 验收标准 | 证据位置 |
| :---: | :--- | :--- |
| 1 | **MoonBit 为主要实现语言** | GitHub Linguist 统计 MoonBit 占约 **66.2%**（360 KB，46 个 `.mbt` 文件，约 12.3k 行含单测），Python 仅占 **0.7%**（3.6 KB 速度基准脚本）；本地实测 `moonc v1.0.0-rc3`（满足 ≥ 1.0.0-rc3） |
| 2 | **公开仓库 + OSI 许可证 + 合规边界** | 公开仓库 MIT 协议（[LICENSE](../LICENSE)），[THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) 与 [docs/SCOPE.md](SCOPE.md) 明确 0 行上游源码拷贝，外部包 `L76148/moonchess@0.1.1` / `wbgxiaosu/xiangqi@0.2.3` 均为 Apache-2.0 |
| 3 | **清晰文档与可运行示例** | [README.md](../README.md)、[README.mbt.md](../README.mbt.md)（包页首屏 + 4 段文档测试）、一键入口 `start.cmd`、终端 `bin/moon-play.mjs` 与 9 项 `moon run cmd/cli` 示例 |
| 4 | **自动化测试与 CI** | 三端 `wasm-gc / wasm / js` 全量 **68/68 测试**零警告通过（[ci.yml](../.github/workflows/ci.yml)），另有 10 项 UCI/UCCI 排队与退出测试及对局冒烟测试 |
| 5 | **AI 使用可解释性** | [docs/AI_USAGE.md](AI_USAGE.md) 透明披露协作工具、维护者主导决策、验证闭环与媒体素材来源 |
| 6 | **mooncakes.io 发布** | 发布 `dingyinpc/moon-board-ai@0.1.2` 并在空项目执行 `moon add dingyinpc/moon-board-ai@0.1.2` 验证可正常拉取编译 |

## 3. 评测数据的统计口径补充说明

为保持与初审申报书及 README 原文完全一致，原性能数字未作删改；在此补充更严谨的实验口径说明：

- **PVS + 非对称 Aspiration Windows + LMR + History 剪枝收益（-42% / -48% 节点削减）**：同局面、同深度（`d=4`）、同位棋盘评估函数下的确定性严格对照，可通过 `moon run cmd/cli -- bench` 一键复现。
- **MoonBit vs 纯 Python 速度对比（255.9 ms vs 1,108.8 ms，4.3×）**：对照基线 `tools/bots/py_ab_baseline.py` 为未开静态搜索的纯 Python Alpha-Beta，用于直观展示编译态 MoonBit 与纯 Python 的工程执行效率差异（可通过 `python tools/bench_moonbit_vs_python.py` 复现）。
- **2 局实战冒烟对弈（2-0，Elo +400）**：`+400` 为 `arena/` 对 100% 胜率的数学截断估计值；由于 2 局样本量较小，该测试仅作为换先完整对局稳定性与零弃权流程验证，不作为统计意义上的正式棋力 Elo 结论。

## 4. 初审后变更说明

从初审版本 `8ead71e`（2026-12-08）到 `v0.1.2`，通用搜索、SDK、竞技场、外部依赖及原申报书保持不变。

| 提交 | 类型 | 内容 |
|---|---|---|
| `d982599` | docs | `README.mbt.md` 包页首屏、`docs/{SCOPE,PROTOCOLS,AI_USAGE,ACCEPTANCE_NOTES}.md` |
| `355ebe4` | web/bridge | 浏览器演示层：重复局面判罚、评估条校准、布局调整 |
| `303a4cb` | web/studio | 浏览器演示层：默认音效/BGM、主题、Master vs Neon、audio Range |
| `b1f2977` | chore | `.moonignore`（排除 `web/assets/` 与 `PROPOSAL.md`） |
| `2f0b316` | chore | 升级 MoonBit 1.0.0-rc3（`moon 0.1.20261218`）：刷新 16 个 `pkg.generated.mbti` 生成头，更新工具链版本说明；未改 `.mbt` 源码与公开 API |
| `v0.1.1` | fix | 修复 UCI/UCCI 连续指令、象棋 FEN 无吃子计数与 JS 命令行解析，补充 2 个棋规测试、4 个协议子进程测试与 JS 示例输出检查，说明 Python 脚本的本机运行权限 |
| `v0.1.2` | fix | 修复国际象棋第 100 半回合将杀误判及 UCI/UCCI 连续退出，补充棋规、搜索、Web 悔棋与重做、五子棋 VCF 和协议退出测试，增加 SDK 导入示例 |
