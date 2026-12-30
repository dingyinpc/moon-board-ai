# UCI (April 2006) 与 UCCI (v3.0) 协议符合性对照表

本文档将本项目实现的每条 UCI / UCCI 协议指令精确映射到源码实现、单元测试与 GitHub Actions CI 实测断言，便于逐条核对。

- **异步宿主层**：`bin/proto-runner.mjs`（由 `bin/moon-uci.mjs` / `bin/moon-ucci.mjs` 启动）通过 Node `worker_threads` + `SharedArrayBuffer` 原子停止位驱动 `bridge/stdio/stdio.mbt`，在 `go infinite` / `go ponder` 搜索期间实时响应 `isready`、`ponderhit` 与 `stop`。

在仓库根目录执行 `moon build bridge/stdio --target js --release` 和 `node --test tools/protocol-queue.test.mjs`，可以验证 UCI 与 UCCI 在同一批输入中连续收到 `position`、`go` 及 `isready`、`ponderhit` 或 `quit` 时的响应顺序。退出测试保持标准输入打开，检查无限搜索和后台思考能否在收到 `quit` 后正常退出。另有测试覆盖输入流关闭时取消排队中的无限搜索。

## 1. 国际象棋 UCI（April 2006 规范）

| 命令 | 方向 | 实现位置 | 单元测试 / CI 验证位置 | 关键行为说明 |
| :--- | :---: | :--- | :--- | :--- |
| `uci` | GUI→引擎 | `protocol/uci/uci.mbt` (`handle_line`) | `protocol/uci/uci_test.mbt` (`UCI handshake...`)；`ci.yml` L49 | 返回 `id name`、`id author`、全部 `option` 声明与 `uciok` |
| `debug [on\|off]` | GUI→引擎 | `protocol/uci/uci.mbt` (`handle_line`) | `protocol/uci/uci_test.mbt` (`UCI searchmoves...`) | 切换 `debug_mode` 并输出 `info string debug on/off` |
| `isready` | GUI→引擎 | `protocol/uci/uci.mbt` (`handle_line`)；`bin/proto-runner.mjs` | `uci_test.mbt` (`go infinite...`)；`ci.yml` L49, L60-63 | 空闲及搜索进行中均实时返回 `readyok` |
| `setoption name ...` | GUI→引擎 | `protocol/uci/uci.mbt` (`handle_setoption`) | `uci_test.mbt` (`UCI searchmoves...`)；`ci.yml` L49 | 支持 `Hash`、`Clear Hash`、`MultiPV`、`Ponder`、`Depth`、`Engine`、`Simulations` |
| `register` | GUI→引擎 | `protocol/uci/uci.mbt` (`handle_line`) | `uci_test.mbt` (`UCI searchmoves...`)；`ci.yml` L49 | 处理 `register later` / `name ... code ...`，返回 `registration checking` 与 `registration ok` |
| `ucinewgame` | GUI→引擎 | `protocol/uci/uci.mbt` (`handle_line`) | `uci_test.mbt` (`UCI handshake...`) | 重置棋局并清空置换表 `ab_engine.clear_tt()` |
| `position [startpos\|fen] [moves ...]` | GUI→引擎 | `protocol/uci/uci.mbt` (`handle_position`) | `uci_test.mbt` 全 4 项单测；`ci.yml` L49, L55 | 完整重放合法走法序列并维护历史重复表 |
| `go searchmoves <m1>...` | GUI→引擎 | `protocol/uci/uci.mbt` (`parse_go_params`, `handle_go`)；`search/alphabeta/alphabeta.mbt` (`filter_root_moves`) | `uci_test.mbt` L101；`README.mbt.md` L70/L76；`ci.yml` L49 | 严格限定根节点候选且**不写入根 TT（防污染）**；合法交集为空返回 `bestmove 0000` |
| `go depth / nodes / movetime / mate / wtime / btime / winc / binc / movestogo` | GUI→引擎 | `protocol/uci/uci.mbt` (`parse_go_params`, `time_budget_to_search_limits`) | `uci_test.mbt` L23, L101 | 完整解析深度、节点、时钟增量与 `mate <x>` 提前收敛目标 |
| `go infinite` + `stop` | GUI→引擎 | `protocol/uci/uci.mbt` (`begin_line`, `step_search`, `stop_search`)；`bin/proto-runner.mjs` | `uci_test.mbt` L49；`README.mbt.md` L81-83；`ci.yml` L55-63 | 迭代加深持续搜索并保持 `bestmove` 直至收到 `stop` 毫秒级输出 |
| `go ponder` + `ponderhit` / `stop` | GUI→引擎 | `protocol/uci/uci.mbt` (`handle_line`, `begin_line`)；`bin/proto-runner.mjs` | `uci_test.mbt` L101；`ci.yml` L64-77 | `ponderhit` 无缝切入计时搜索，`stop` 立即中断（覆盖命中与未命中双路径） |
| `quit` / `d` | GUI→引擎 | `protocol/uci/uci.mbt` (`handle_line`) | `uci_test.mbt` 全 4 项单测；`ci.yml` L49 | 安全终止搜索并退出进程；`d` 输出 ASCII 棋盘与当前 FEN |

> 非必需商业项说明：MIT 开源项目不引入防盗版 `copyprotection` 校验，不附带第三方商业开局库文件。

## 2. 中国象棋 UCCI（v3.0 规范）

| 命令 | 方向 | 实现位置 | 单元测试 / CI 验证位置 | 关键行为说明 |
| :--- | :---: | :--- | :--- | :--- |
| `ucci` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`handle_line`) | `protocol/ucci/ucci_test.mbt` L2；`ci.yml` L50 | 返回 `id name`、`id copyright`、`id author`、全部 `option` 与 `ucciok` |
| `debug [on\|off]` / `isready` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`handle_line`)；`bin/proto-runner.mjs` | `ucci_test.mbt` L45, L96；`ci.yml` L50, L60-63 | 搜索期可实时应答 `readyok` |
| `setoption ...` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`handle_setoption`) | `ucci_test.mbt` L96 | 支持 `depth`、`engine`、`hashsize`、`clearhash`、`usemillisec`、`ponder`、`newgame` |
| `uccinewgame` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`handle_line`) | `ucci_test.mbt` L24 | 重置棋局、清空禁着与置换表 |
| `position [startpos\|fen] [moves ...]` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`parse_xiangqi_position`, `handle_position`) | `ucci_test.mbt` 全 4 项单测；`ci.yml` L50, L56 | 同时兼容红方 `w` / `r` FEN 标记并更新长将检测状态 |
| `banmoves <m1>...` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`build_root_filter`, `handle_line`) | `ucci_test.mbt` L24, L96 | 真实根节点排除禁着（不污染 TT）；全禁返回 `nobestmove` |
| `go searchmoves / draw / depth / nodes / time / movetime` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`parse_go_params`, `handle_go`, `format_bestmove_line`) | `ucci_test.mbt` L24, L96；`ci.yml` L50 | 兼容 `time/opptime/increment/movestogo` 与 `usemillisec` 换算；支持 `draw` 提和响应 |
| `go depth infinite` / `go infinite` + `stop` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`begin_line`, `step_search`, `stop_search`)；`bin/proto-runner.mjs` | `ucci_test.mbt` L45；`ci.yml` L56-63 | 持续加深搜索并保持输出直至收到 `stop` |
| `go ponder` + `ponderhit [draw]` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`handle_line`, `begin_line`) | `ucci_test.mbt` L96 | 后台思考与命中切换计时 |
| `probe [startpos\|fen] [moves ...]` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`handle_probe`) | `ucci_test.mbt` L96；`ci.yml` L50 | 查询置换表返回 `pophash [bestmove <mv>] [exact\|lowerbound\|upperbound <score> depth <d>]` |
| `quit` | 界面→引擎 | `protocol/ucci/ucci.mbt` (`handle_line`) | `ucci_test.mbt` L2；`ci.yml` L50 | 返回标准结束符 `bye` 并安全退出 |
